#!/bin/sh
# Gives a new, empty Jellyfin test server a user and two small libraries.
#   jellyfin-setup.sh <address> <media folder as the server sees it> <same folder from here> [ffmpeg]
set -e
J=$1; media=$2; here=$3; ffmpeg=${4:-ffmpeg}
film="$here/Movies/Big Buck Bunny (2008)"; show="$here/Shows/Pioneer One (2010)"
mkdir -p "$film" "$show/Season 01"
"$ffmpeg" -nostdin -loglevel error -y -f lavfi -i testsrc=size=1280x720:rate=24 -f lavfi -i sine=frequency=440 \
  -t 400 -c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a aac "$here/plain.mp4"
printf ';FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1\nSTART=0\nEND=200\ntitle=One\n[CHAPTER]\nTIMEBASE=1/1\nSTART=200\nEND=400\ntitle=Two\n' > "$here/chapters.txt"
"$ffmpeg" -nostdin -loglevel error -y -i "$here/plain.mp4" -i "$here/chapters.txt" -map 0 -map_metadata 1 -map_chapters 1 -c copy "$film/Big Buck Bunny (2008).mp4"
rm "$here/plain.mp4" "$here/chapters.txt"
"$ffmpeg" -nostdin -loglevel error -y -f lavfi -i smptebars=size=400x600 -frames:v 1 "$film/poster.jpg"
"$ffmpeg" -nostdin -loglevel error -y -f lavfi -i testsrc2=size=1280x720 -frames:v 1 "$film/backdrop.jpg"
printf '1\n00:00:01,000 --> 00:05:00,000\nTiggzTV test subtitle\n' > "$film/Big Buck Bunny (2008).en.srt"
cat > "$film/movie.nfo" <<'X'
<movie><title>Big Buck Bunny</title><year>2008</year><genre>Animation</genre><mpaa>G</mpaa><rating>6.4</rating><premiered>2008-04-10</premiered><plot>A large rabbit takes revenge.</plot><uniqueid type="tmdb" default="true">10378</uniqueid><uniqueid type="imdb">tt1254207</uniqueid><actor><name>Test Actor</name><role>Bunny</role></actor><director>Sacha Goedegebure</director><trailer>plugin://plugin.video.youtube/?action=play_video&amp;videoid=aqz-KE-bpKQ</trailer></movie>
X
printf '<tvshow><title>Pioneer One</title><year>2010</year><genre>Drama</genre><plot>A test show.</plot><uniqueid type="tvdb" default="true">170551</uniqueid></tvshow>\n' > "$show/tvshow.nfo"
for e in 1 2 3; do cp "$film/Big Buck Bunny (2008).mp4" "$show/Season 01/Pioneer One (2010) - S01E0$e.mp4"; done

A='Authorization: MediaBrowser Client="t", Device="t", DeviceId="t", Version="1"'
for i in $(seq 1 60); do curl -sf -o /dev/null -H "$A" "$J/Startup/Configuration" && break; sleep 3; done
post() { curl -sf -o /dev/null -H "$1" -H 'Content-Type: application/json' -X POST ${3:+-d "$3"} "$2"; }
post "$A" "$J/Startup/Configuration" '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}'
curl -sf -o /dev/null -H "$A" "$J/Startup/User"
post "$A" "$J/Startup/User" '{"Name":"tester","Password":"testpass"}'
post "$A" "$J/Startup/Complete"
token=$(curl -sf -H "$A" -H 'Content-Type: application/json' -d '{"Username":"tester","Pw":"testpass"}' "$J/Users/AuthenticateByName" |
  python3 -I -c 'import sys,json;print(json.load(sys.stdin)["AccessToken"])')
AT="Authorization: MediaBrowser Token=\"$token\", Client=\"t\", Device=\"t\", DeviceId=\"t\", Version=\"1\""
enc() { python3 -I -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }
post "$AT" "$J/Library/VirtualFolders?name=Movies&collectionType=movies&paths=$(enc "$media/Movies")&refreshLibrary=true"
post "$AT" "$J/Library/VirtualFolders?name=Shows&collectionType=tvshows&paths=$(enc "$media/Shows")&refreshLibrary=true"
for i in $(seq 1 60); do
  count=$(curl -sf -H "$AT" "$J/Items?recursive=true&includeItemTypes=Movie,Episode" | python3 -I -c 'import sys,json;print(len(json.load(sys.stdin)["Items"]))')
  [ "$count" = 4 ] && break
  # A scan that started with the first library can miss the second one.
  [ $((i % 10)) = 5 ] && post "$AT" "$J/Library/Refresh"
  sleep 3
done
[ "$count" = 4 ] || { echo "the test films did not appear" >&2; exit 1; }
echo "$token"
