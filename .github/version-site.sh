#!/bin/sh
# Gives every file the pages load an address made from its content (style.css?v=1a2b3c4d), so nobody's browser shows
# a new page with an old style, script or picture. Runs when the site is published.
set -eu
cd "$(dirname "$0")/../site"
perl -MDigest::MD5 -i -pe '
	s{\b(src|href)="((?:style\.css|script\.js|icon\.svg|img/[^"?]+))"}{
		open my $f, "<:raw", $2 or die "$ARGV loads $2, which is missing\n";
		sprintf q(%s="%s?v=%s"), $1, $2, substr(Digest::MD5->new->addfile($f)->hexdigest, 0, 8)
	}ge' index.html about.html
