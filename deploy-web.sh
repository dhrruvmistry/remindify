#!/bin/sh
# Builds the web version and publishes it to Vercel.
# This is the only way to publish: vercel.json turns off publishing on push,
# because Vercel can't build Flutter and would replace the site with the source.
set -e
cd "$(dirname "$0")"
flutter build web --release --no-web-resources-cdn
cat > build/web/vercel.json <<'J'
{ "headers": [{ "source": "/(.*)", "headers": [{ "key": "X-Content-Type-Options", "value": "nosniff" }, { "key": "Referrer-Policy", "value": "strict-origin-when-cross-origin" }] }] }
J
npx vercel link --cwd build/web --project remindify-sky --yes
npx vercel deploy --cwd build/web --prod --yes
