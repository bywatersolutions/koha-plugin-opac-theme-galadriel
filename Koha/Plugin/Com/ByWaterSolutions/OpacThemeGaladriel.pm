package Koha::Plugin::Com::ByWaterSolutions::OpacThemeGaladriel;

no warnings 'redefine';

## It's good practive to use Modern::Perl
use Modern::Perl;

## Required for all plugins
use base qw(Koha::Plugins::Base);

# This block allows us to load external modules stored within the plugin itself
# In this case it's Template::Plugin::Filter::Minify::JavaScript/CSS and deps
# cpanm --local-lib=. -f Template::Plugin::Filter::Minify::CSS from asssets dir
BEGIN {
    use Config;
    use C4::Context;

    my $pluginsdir = C4::Context->config('pluginsdir');
    my @pluginsdir = ref($pluginsdir) eq 'ARRAY' ? @$pluginsdir : $pluginsdir;
    my $plugin_libs = '/Koha/Plugin/Com/ByWaterSolutions/OpacThemeGaladriel/lib/perl5';

    foreach my $plugin_dir (@pluginsdir){
        my $local_libs = "$plugin_dir/$plugin_libs";
        unshift( @INC, $local_libs );
        unshift( @INC, "$local_libs/$Config{archname}" );
    }
}
## We will also need to include any Koha libraries we want to access
use JavaScript::Minifier qw(minify);

## Here we set our plugin version
our $VERSION = "v1.2.5";

our $metadata = {
    name            => 'Galadriel OPAC Theme plugin',
    author          => 'ByWater Solutions',
    description     => 'Install the Galadriel OPAC theme',
    date_authored   => '2018-01-29',
    date_updated    => '2026-12-13',
    minimum_version => '26.05',
    maximum_version => undef,
    version         => $VERSION,
};

# validate CSS, we should only allow CSS that is configurablae with the plugins 
my @CSS_RULES = (
    # check that hexcodes are actually hexcodes, must be 6 digit. Native color picker  
    [ qr/_color$/ => qr/^#[0-9a-fA-F]{6}$/ ],

    # the following options should only make numbers 
    [ qr/^(?:header_height|header_width|moresearches_font_size|cover_height|cover_width|border_padding|online_resource_font_size)$/
        => qr/^\d{1,4}$/ ],

    #logo URL must begin with http or https 
    [ qr/^(?:header_url|cover_url)$/ => qr{^(?:https?://|/)[^\s"'()<>\\]*$} ],
);

# koha logos, we only allow the following 3
my %KOHA_LOGOS = map { $_ => 1 } qw(
    /opac-tmpl/bootstrap/images/koha-logo-navbar-black.png
    /opac-tmpl/bootstrap/images/koha-green-logo.png
    /opac-tmpl/bootstrap/images/koha-logo-navbar.png
);

sub new {
    my ( $class, $args ) = @_;

    ## We need to add our metadata here so our base class can access it
    $args->{'metadata'} = $metadata;
    $args->{'metadata'}->{'class'} = $class;

    ## Here, we call the 'new' method for our base class
    ## This runs some additional magic and checking
    ## and returns our actual $self
    my $self = $class->SUPER::new($args);

    return $self;
}

sub configure {
    my ( $self, $args ) = @_;
    my $cgi = $self->{'cgi'};

    my $dbh = C4::Context->dbh;

    my $op = $cgi->param('op') // q{};

    unless ( $op eq 'cud-save' ) {
        my $template = $self->get_template( { file => 'configure.tt' } );

        my $query = q{SELECT * FROM plugin_data WHERE plugin_class = 'Koha::Plugin::Com::ByWaterSolutions::OpacThemeGaladriel'};
        my $sth = $dbh->prepare( $query );
        $sth->execute();
        my $data;
        while ( my $r = $sth->fetchrow_hashref ) {
            $data->{ $r->{plugin_key} } = $r->{plugin_value}
        }

        $template->param(%$data);

        print $cgi->header(
            {
                -type     => 'text/html',
                -charset  => 'UTF-8',
                -encoding => "UTF-8"
            }
        );
        print $template->output();
    }
    else {
        my $data = { $cgi->Vars };
        delete $data->{ $_ } for qw( method save class csrf_token );

        $data = _sanitize($data);

        $dbh->do(q{DELETE FROM plugin_data WHERE plugin_key LIKE "enable%" AND plugin_class = 'Koha::Plugin::Com::ByWaterSolutions::OpacThemeGaladriel'});
        $self->store_data($data);

        $self->update_opacheader($data);
        $self->update_opaccredits($data);
        $self->update_galadriel_js($data);
        $self->update_galadriel_css($data);
        $self->go_home();
    }
}

sub opac_js {
        my ( $self ) = @_;
        my $js = $self->retrieve_data('galadriel_js');
        return "<script" . _csp_nonce_attribute() . ">" . $js . "</script>" if $js;
}

sub opac_head {
        my ( $self ) = @_;
        my $css = $self->retrieve_data('galadriel_css') // "";
        return "<style" . _csp_nonce_attribute() . ">" . $css . "</style>" if $css;
}

# When Koha sends a Content-Security-Policy header, the browser only runs
# inline <script> and <style> elements that carry the per-request nonce.
# Koha puts opac_js/opac_head output on the page as-is, so the plugin has to
# add the nonce itself. Returns ' nonce="..."', or '' when CSP is off or this
# Koha version has no CSP support.
sub _csp_nonce_attribute {
    my $nonce = eval {
        require Koha::ContentSecurityPolicy;
        my $csp = Koha::ContentSecurityPolicy->new;
        $csp->is_enabled ? $csp->get_nonce : undef;
    };
    return q{} unless defined $nonce && $nonce =~ m{^[A-Za-z0-9_\-+/=]+$};
    return qq{ nonce="$nonce"};
}

## This is the 'install' method. Any database tables or other setup that should
## be done when the plugin if first installed should be executed in this method.
## The installation method should always return true if the installation succeeded
## or false if it failed.
sub install() {
    my ( $self, $args ) = @_;

    return 1;
}

## This method will be run just before the plugin files are deleted
## when a plugin is uninstalled. It is good practice to clean up
## after ourselves!
sub uninstall() {
    my ( $self, $args ) = @_;
}


sub update_opacheader {
    my ($self, $data) = @_;

    my $opacheader = C4::Context->preference('opacheader');
    $opacheader =~ s/\n*<!-- JS and CSS for Koha Galadriel OPAC Theme Plugin.*End of JS and CSS for Koha Galadriel OPAC Theme Plugin -->//gs;

    my $template = $self->get_template( { file => 'opacheader.tt' } );
    $template->param(%$data);

    my $template_output = $template->output();

    $template_output = qq|\n<!-- JS and CSS for Koha Galadriel OPAC Theme Plugin 
   This JS was added automatically by installing the Koha Galadriel OPAC Theme Plugin
   Please do not modify -->|
      . $template_output
      . q|<!-- End of JS and CSS for Koha Galadriel OPAC Theme Plugin -->|;

    $opacheader .= $template_output;
    C4::Context->set_preference( 'opacheader', $opacheader );
}

sub update_opaccredits {
    my ($self, $data) = @_;

    my $opaccredits = C4::Context->preference('opaccredits');
    $opaccredits =~ s/\n*<!-- JS and CSS for Koha Galadriel OPAC Theme Plugin.*End of JS and CSS for Koha Galadriel OPAC Theme Plugin -->//gs;

    my $template = $self->get_template( { file => 'opaccredits.tt' } );
    $template->param(%$data);

    my $template_output = $template->output();

    $template_output = qq|\n<!-- JS and CSS for Koha Galadriel OPAC Theme Plugin 
   This JS was added automatically by installing the Koha Galadriel OPAC Theme Plugin
   Please do not modify -->|
      . $template_output
      . q|<!-- End of JS and CSS for Koha Galadriel OPAC Theme Plugin -->|;

    $opaccredits .= $template_output;
    C4::Context->set_preference( 'opaccredits', $opaccredits );
}

sub update_galadriel_js {
    my ($self, $data) = @_;

    my $template = $self->get_template( { file => 'galadrieljs.tt' } );
    $template->param(%$data);

    my $galadriel_js = $template->output();

    $galadriel_js = minify( input => $galadriel_js );
    $self->store_data({ galadriel_js => $galadriel_js });

}

sub update_galadriel_css {
    my ($self, $data) = @_;

    # Sanatize CSS
    $data = _sanitize($data);

    my $template = $self->get_template( { file => 'galadrielcss.tt' } );
    $template->param(%$data);

    my $galadriel_css = $template->output();

    $galadriel_css = minify( input => $galadriel_css );
    $self->store_data({ galadriel_css => $galadriel_css });

}

# subroutine for sanatazing Galadriels various inputs
# check each time we have. If an input is invalid it is left empty 
sub _sanitize {
    my ($data) = @_;
    my %clean = %$data;

    for my $key ( keys %clean ) {
        next if $key =~ /^enable_/;    # the checkboxes themselves
        my $value = $clean{$key} // '';
        $value =~ s/^\s+|\s+$//g;
        $value =~ s/\s*px$//i if $key =~ $CSS_RULES[1][0];
        next if $value eq '';

        my $valid;
        if ( $key eq 'koha_logo_color' ) {
            $valid = $KOHA_LOGOS{$value};
        } else {
            my ($rule) = grep { $key =~ $_->[0] } @CSS_RULES;
            next unless $rule;    # not used in the CSS
            $valid = $value =~ $rule->[1];
        }

        if ($valid) {
            $clean{$key} = $value;
        } else {
            $clean{$key} = '';
            delete $clean{"enable_$key"};
        }
    }
    return \%clean;
}

1;
