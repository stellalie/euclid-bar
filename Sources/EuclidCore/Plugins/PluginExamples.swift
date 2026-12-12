import Foundation

/// The example plugins that show views, typed arguments and Raycast script commands.
/// `emoji.tsv` is Unicode's emoji-test.txt (fully qualified, up to Emoji 15.1, no skin tones).
extension PluginGuide {
    static let raycastManifest = #"""
name = "Raycast scripts"
description = "Raycast script commands from a folder: each is a row, `rc <name> <args>` runs one with arguments."

[source]                  # every script, as a row; ↵ runs it (asking for its arguments first)
run = "./list.sh"
refresh_minutes = 5

[answer]                  # `rc weather Sydney`: the matching scripts, ready to run with "Sydney"
run    = "./list.sh"
prefix = "rc"

[settings]
folders = "~/.config/euclid/raycast"   # space-separated; e.g. a clone of github.com/raycast/script-commands
"""#

    static let raycastList = #"""
#!/bin/bash
# Lists Raycast script commands (github.com/raycast/script-commands) as Euclid items.
# As an answer, $1 is what follows `rc`: the first word picks scripts, the rest are their arguments.
query=$1
here=$(pwd)
files=()
for d in ${EUCLID_SETTING_FOLDERS:-~/.config/euclid/raycast}; do
  d=${d/#\~/$HOME}
  [ -d "$d" ] || continue
  while IFS= read -r f; do files+=("$f"); done < <(
    find "$d" -maxdepth 3 -type f -size -200k ! -name '.*' ! -name '*.md' ! -name '*.png' ! -name '*.jpg' \
      ! -name '*.jpeg' ! -name '*.svg' ! -name '*.gif' ! -name '*.json' ! -name '*.txt' 2>/dev/null | sort)
done
if [ ${#files[@]} -eq 0 ]; then
  [ -n "$query" ] && exit 0
  echo '{"title":"No Raycast scripts yet","subtitle":"Put script commands in ~/.config/euclid/raycast, or set folders in [plugin.raycast]","open":"https://github.com/raycast/script-commands","icon":"terminal","id":"raycast:none"}'
  exit 0
fi

# An inline script's output (first line, 3 s at most) becomes its subtitle, as in Raycast.
capped() {
  local out pid; out=$(mktemp)
  (cd "$(dirname "$1")" && exec "$1" >"$out" 2>/dev/null) & pid=$!
  (sleep 3; kill "$pid") >/dev/null 2>&1 &
  wait "$pid" 2>/dev/null
  awk 'NF { gsub(/\033\[[0-9;]*[A-Za-z]/, ""); print; exit }' "$out"; rm -f "$out"
}

awk -v query="$query" -f "$here/scan.awk" "${files[@]}" | while IFS= read -r line; do
  case $line in
    @inline*)
      file=${line#@inline	}; json=${file#*	}; file=${file%%	*}
      sub=$(capped "$file" | awk '{ gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/[\001-\037]/, " "); print }')
      printf '%s,"subtitle":"%s"}\n' "$json" "$sub" ;;
    *) printf '%s\n' "$line" ;;
  esac
done
"""#

    static let raycastScan = #"""
# Reads the `@raycast.*` comments at the top of each script and prints one Euclid item per script.
function esc(s,   n, p, i, out) {
  n = split(s, p, "\\"); out = p[1]; for (i = 2; i <= n; i++) out = out "\\\\" p[i]
  n = split(out, p, "\""); out = p[1]; for (i = 2; i <= n; i++) out = out "\\\"" p[i]
  gsub(/[\001-\037]/, " ", out)
  return "\"" out "\""
}
function sq(s,   n, p, i, out) {  # quoted for the shell
  n = split(s, p, "'"); out = p[1]; for (i = 2; i <= n; i++) out = out "'\"'\"'" p[i]
  return "'" out "'"
}
function reset() { title = mode = pkg = desc = icon = confirm = ""; nargs = 0; split("", argj) }
function flush(   dir, base, name, w, rest, given, i, run, args, json, k, last) {
  if (file == "" || title == "") return
  dir = file; sub(/\/[^\/]*$/, "", dir)
  base = file; sub(/^.*\//, "", base); sub(/\.[^.]*$/, "", base); base = tolower(base)
  name = tolower(title); gsub(/ /, "", name)
  run = "./run.sh " sq(file)
  args = ""
  for (i = 1; i <= 3; i++) if (i in argj && argj[i] ~ /^\{.*\}$/) args = args (args == "" ? "" : ",") argj[i]
  shown = title
  if (query != "") {
    w = query; sub(/[ \t].*$/, "", w); w = tolower(w)
    rest = query; if (!sub(/^[^ \t]+[ \t]+/, "", rest)) rest = ""
    given = rest
    if (index(base, w) != 1 && index(name, w) != 1 && index(tolower(title), w) == 0) return
    if (++answered > 8) return
    if (rest != "" && nargs > 0) {  # the first words fill the first arguments, the last gets the rest
      for (k = 1; k < nargs && match(rest, /^[^ \t]+[ \t]+/); k++) {
        last = substr(rest, 1, RLENGTH); sub(/[ \t]+$/, "", last)
        run = run " " sq(last); rest = substr(rest, RLENGTH + 1)
      }
      run = run " " sq(rest); shown = title " · " given
      args = ""
    }
  }
  if (icon ~ /^https?:/) icon = ""
  else if (icon ~ /\.(png|jpe?g|gif|icns|tiff?|pdf)$/ && icon !~ /^[\/~]/) icon = dir "/" icon
  json = "{\"title\":" esc(shown) ",\"run\":" esc(run) ",\"icon\":" esc(icon == "" ? "terminal" : icon) \
         ",\"label\":\"Script\",\"id\":" esc("raycast:" file (shown == title ? "" : ":" query))
  if (desc != "") json = json ",\"preview\":" esc(desc)
  if (args != "") json = json ",\"arguments\":[" args "]"
  if (mode == "inline" && query == "") { print "@inline\t" file "\t" json; return }
  print json (pkg != "" ? ",\"subtitle\":" esc(pkg) : desc != "" ? ",\"subtitle\":" esc(desc) : "") "}"
}
FNR == 1 { flush(); file = FILENAME; reset() }
FNR > 60 { nextfile }
/^[ \t]*(#|\/\/|--)[ \t]*@raycast\.[A-Za-z0-9]+/ {
  line = $0; sub(/^[ \t]*(#|\/\/|--)[ \t]*@raycast\./, "", line)
  key = line; sub(/[ \t].*$/, "", key)
  val = line; if (!sub(/^[^ \t]+[ \t]+/, "", val)) val = ""; sub(/[ \t\r]+$/, "", val)
  if (key == "title") title = val
  else if (key == "mode") mode = val
  else if (key == "packageName") pkg = val
  else if (key == "description") desc = val
  else if (key == "icon") icon = val
  else if (key ~ /^argument[1-3]$/) { k = substr(key, 9) + 0; argj[k] = val; if (k > nargs) nargs = k }
}
END { flush() }
"""#

    static let raycastRun = #"""
#!/bin/bash
# Runs one Raycast script command the way Raycast does, and prints what Euclid should show:
# fullOutput → a detail view with the output; compact/inline → the last line in the footer;
# silent → nothing (errors still show). needsConfirmation asks first.
script=$1; shift
jstr() { printf '%s' "$1" | awk 'BEGIN { ORS = "" } { gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/[\001-\037]/, " "); if (NR > 1) print "\\n"; print }' | { printf '"'; cat; printf '"'; }; }
header() { head -n 60 "$script" | sed -nE "s/^[[:space:]]*(#|\/\/|--)[[:space:]]*@raycast\.$1[[:space:]]+//p" | head -n 1 | sed 's/[[:space:]]*$//'; }
notice() { printf '{"notice":%s}\n' "$(jstr "$1")"; }

[ -f "$script" ] || { notice "⚠︎ $script is gone"; exit 0; }
title=$(header title); title=${title:-$(basename "$script")}
[ -x "$script" ] || { notice "⚠︎ $title isn't executable: chmod +x $script"; exit 0; }

if [ "$(header needsConfirmation)" = true ] && [ -z "$EUCLID_CONFIRMED" ]; then
  cmd="EUCLID_CONFIRMED=1 ./run.sh $(printf '%q ' "$script" "$@")"
  printf '{"view":"list","title":%s}\n' "$(jstr "Run “$title”?")"
  printf '{"title":%s,"run":%s,"icon":"play.fill","id":"run"}\n' "$(jstr "Run $title")" "$(jstr "$cmd")"
  printf '{"title":"Cancel","run":"true","icon":"xmark","id":"cancel"}\n'
  exit 0
fi

# Arguments marked "percentEncoded" go in URL-encoded, as Raycast passes them.
urlencode() {  # byte by byte, so it's the same in any locale
  local out= h
  for h in $(printf '%s' "$1" | od -An -tx1 -v); do
    case $h in
      2d|2e|5f|7e|3[0-9]|4[1-9a-f]|5[0-9a]|6[1-9a-f]|7[0-9a]) out+=$(printf "\\x$h") ;;
      *) out+=%$(printf '%s' "$h" | tr a-f A-F) ;;
    esac
  done
  printf '%s' "$out"
}
args=()
for ((i = 1; i <= $#; i++)); do
  a=${!i}
  case $(header "argument$i") in *'"percentEncoded"'*[Tt]rue*) a=$(urlencode "$a") ;; esac
  args+=("$a")
done

cwd=$(header currentDirectoryPath); cwd=${cwd/#\~/$HOME}
cd "${cwd:-$(dirname "$script")}" 2>/dev/null || { notice "⚠︎ $title: no folder $cwd"; exit 0; }
out=$("$script" ${args[@]+"${args[@]}"} 2>&1); status=$?
out=$(printf '%s' "$out" | sed "s/$(printf '\033')\[[0-9;]*[A-Za-z]//g")
last=$(printf '%s\n' "$out" | awk 'NF { l = $0 } END { print l }')

if [ $status -ne 0 ]; then notice "⚠︎ $title: ${last:-exit $status}"; [ "$(header mode)" = fullOutput ] || exit 0; fi
case $(header mode) in
  fullOutput) printf '{"view":"detail","title":%s,"code":true}\n%s\n' "$(jstr "$title")" "$out" ;;
  silent) ;;
  *) [ -n "$last" ] && [ $status -eq 0 ] && notice "$last" ;;
esac
exit 0
"""#

    static let emojiManifest = #"""
name = "Emoji"
description = "Emoji picker: “Emoji” opens a grid, `emoji heart` lists matches. ↵ pastes, ⌘C copies."

[source]                  # one row, “Emoji”: ↵ opens the grid (grid.sh prints a view)
run = "./items.sh"
refresh_minutes = 1440

[answer]                  # `emoji heart`
run    = "./find.sh"
prefix = "emoji"
"""#

    static let emojiItems = #"""
#!/bin/sh
echo '{"title":"Emoji","subtitle":"Pick from every emoji, ↵ pastes it","run":"./grid.sh","icon":"😀","id":"emoji:grid"}'
"""#

    static let emojiGrid = #"""
#!/bin/sh
# A grid view: the header line, then one item per emoji (emoji.tsv: emoji, name, group).
echo '{"view":"grid","title":"Emoji","placeholder":"Search emoji…","columns":8}'
awk -F '\t' '{ printf "{\"title\":\"%s\",\"subtitle\":\"%s\",\"icon\":\"%s\",\"paste\":\"%s\",\"copy\":\"%s\",\"id\":\"%s\"}\n", $2, $3, $1, $1, $1, $1 }' emoji.tsv
"""#

    static let emojiFind = #"""
#!/bin/sh
# `emoji heart`: the first 9 emoji whose name or group has every word.
awk -F '\t' -v q="$1" '
  BEGIN { n = split(tolower(q), words, /[ \t]+/) }
  { text = tolower($2 " " $3); for (i = 1; i <= n; i++) if (index(text, words[i]) == 0) next
    printf "{\"title\":\"%s  %s\",\"icon\":\"%s\",\"paste\":\"%s\",\"copy\":\"%s\",\"id\":\"%s\"}\n", $1, $2, $1, $1, $1, $1
    if (++shown == 9) exit }' emoji.tsv
"""#

    static let emojiData = #"""
😀	grinning face	face-smiling
😃	grinning face with big eyes	face-smiling
😄	grinning face with smiling eyes	face-smiling
😁	beaming face with smiling eyes	face-smiling
😆	grinning squinting face	face-smiling
😅	grinning face with sweat	face-smiling
🤣	rolling on the floor laughing	face-smiling
😂	face with tears of joy	face-smiling
🙂	slightly smiling face	face-smiling
🙃	upside-down face	face-smiling
🫠	melting face	face-smiling
😉	winking face	face-smiling
😊	smiling face with smiling eyes	face-smiling
😇	smiling face with halo	face-smiling
🥰	smiling face with hearts	face-affection
😍	smiling face with heart-eyes	face-affection
🤩	star-struck	face-affection
😘	face blowing a kiss	face-affection
😗	kissing face	face-affection
☺️	smiling face	face-affection
😚	kissing face with closed eyes	face-affection
😙	kissing face with smiling eyes	face-affection
🥲	smiling face with tear	face-affection
😋	face savoring food	face-tongue
😛	face with tongue	face-tongue
😜	winking face with tongue	face-tongue
🤪	zany face	face-tongue
😝	squinting face with tongue	face-tongue
🤑	money-mouth face	face-tongue
🤗	smiling face with open hands	face-hand
🤭	face with hand over mouth	face-hand
🫢	face with open eyes and hand over mouth	face-hand
🫣	face with peeking eye	face-hand
🤫	shushing face	face-hand
🤔	thinking face	face-hand
🫡	saluting face	face-hand
🤐	zipper-mouth face	face-neutral-skeptical
🤨	face with raised eyebrow	face-neutral-skeptical
😐	neutral face	face-neutral-skeptical
😑	expressionless face	face-neutral-skeptical
😶	face without mouth	face-neutral-skeptical
🫥	dotted line face	face-neutral-skeptical
😶‍🌫️	face in clouds	face-neutral-skeptical
😏	smirking face	face-neutral-skeptical
😒	unamused face	face-neutral-skeptical
🙄	face with rolling eyes	face-neutral-skeptical
😬	grimacing face	face-neutral-skeptical
😮‍💨	face exhaling	face-neutral-skeptical
🤥	lying face	face-neutral-skeptical
🫨	shaking face	face-neutral-skeptical
🙂‍↔️	head shaking horizontally	face-neutral-skeptical
🙂‍↕️	head shaking vertically	face-neutral-skeptical
😌	relieved face	face-sleepy
😔	pensive face	face-sleepy
😪	sleepy face	face-sleepy
🤤	drooling face	face-sleepy
😴	sleeping face	face-sleepy
😷	face with medical mask	face-unwell
🤒	face with thermometer	face-unwell
🤕	face with head-bandage	face-unwell
🤢	nauseated face	face-unwell
🤮	face vomiting	face-unwell
🤧	sneezing face	face-unwell
🥵	hot face	face-unwell
🥶	cold face	face-unwell
🥴	woozy face	face-unwell
😵	face with crossed-out eyes	face-unwell
😵‍💫	face with spiral eyes	face-unwell
🤯	exploding head	face-unwell
🤠	cowboy hat face	face-hat
🥳	partying face	face-hat
🥸	disguised face	face-hat
😎	smiling face with sunglasses	face-glasses
🤓	nerd face	face-glasses
🧐	face with monocle	face-glasses
😕	confused face	face-concerned
🫤	face with diagonal mouth	face-concerned
😟	worried face	face-concerned
🙁	slightly frowning face	face-concerned
☹️	frowning face	face-concerned
😮	face with open mouth	face-concerned
😯	hushed face	face-concerned
😲	astonished face	face-concerned
😳	flushed face	face-concerned
🥺	pleading face	face-concerned
🥹	face holding back tears	face-concerned
😦	frowning face with open mouth	face-concerned
😧	anguished face	face-concerned
😨	fearful face	face-concerned
😰	anxious face with sweat	face-concerned
😥	sad but relieved face	face-concerned
😢	crying face	face-concerned
😭	loudly crying face	face-concerned
😱	face screaming in fear	face-concerned
😖	confounded face	face-concerned
😣	persevering face	face-concerned
😞	disappointed face	face-concerned
😓	downcast face with sweat	face-concerned
😩	weary face	face-concerned
😫	tired face	face-concerned
🥱	yawning face	face-concerned
😤	face with steam from nose	face-negative
😡	enraged face	face-negative
😠	angry face	face-negative
🤬	face with symbols on mouth	face-negative
😈	smiling face with horns	face-negative
👿	angry face with horns	face-negative
💀	skull	face-negative
☠️	skull and crossbones	face-negative
💩	pile of poo	face-costume
🤡	clown face	face-costume
👹	ogre	face-costume
👺	goblin	face-costume
👻	ghost	face-costume
👽	alien	face-costume
👾	alien monster	face-costume
🤖	robot	face-costume
😺	grinning cat	cat-face
😸	grinning cat with smiling eyes	cat-face
😹	cat with tears of joy	cat-face
😻	smiling cat with heart-eyes	cat-face
😼	cat with wry smile	cat-face
😽	kissing cat	cat-face
🙀	weary cat	cat-face
😿	crying cat	cat-face
😾	pouting cat	cat-face
🙈	see-no-evil monkey	monkey-face
🙉	hear-no-evil monkey	monkey-face
🙊	speak-no-evil monkey	monkey-face
💌	love letter	heart
💘	heart with arrow	heart
💝	heart with ribbon	heart
💖	sparkling heart	heart
💗	growing heart	heart
💓	beating heart	heart
💞	revolving hearts	heart
💕	two hearts	heart
💟	heart decoration	heart
❣️	heart exclamation	heart
💔	broken heart	heart
❤️‍🔥	heart on fire	heart
❤️‍🩹	mending heart	heart
❤️	red heart	heart
🩷	pink heart	heart
🧡	orange heart	heart
💛	yellow heart	heart
💚	green heart	heart
💙	blue heart	heart
🩵	light blue heart	heart
💜	purple heart	heart
🤎	brown heart	heart
🖤	black heart	heart
🩶	grey heart	heart
🤍	white heart	heart
💋	kiss mark	emotion
💯	hundred points	emotion
💢	anger symbol	emotion
💥	collision	emotion
💫	dizzy	emotion
💦	sweat droplets	emotion
💨	dashing away	emotion
🕳️	hole	emotion
💬	speech balloon	emotion
👁️‍🗨️	eye in speech bubble	emotion
🗨️	left speech bubble	emotion
🗯️	right anger bubble	emotion
💭	thought balloon	emotion
💤	ZZZ	emotion
👋	waving hand	hand-fingers-open
🤚	raised back of hand	hand-fingers-open
🖐️	hand with fingers splayed	hand-fingers-open
✋	raised hand	hand-fingers-open
🖖	vulcan salute	hand-fingers-open
🫱	rightwards hand	hand-fingers-open
🫲	leftwards hand	hand-fingers-open
🫳	palm down hand	hand-fingers-open
🫴	palm up hand	hand-fingers-open
🫷	leftwards pushing hand	hand-fingers-open
🫸	rightwards pushing hand	hand-fingers-open
👌	OK hand	hand-fingers-partial
🤌	pinched fingers	hand-fingers-partial
🤏	pinching hand	hand-fingers-partial
✌️	victory hand	hand-fingers-partial
🤞	crossed fingers	hand-fingers-partial
🫰	hand with index finger and thumb crossed	hand-fingers-partial
🤟	love-you gesture	hand-fingers-partial
🤘	sign of the horns	hand-fingers-partial
🤙	call me hand	hand-fingers-partial
👈	backhand index pointing left	hand-single-finger
👉	backhand index pointing right	hand-single-finger
👆	backhand index pointing up	hand-single-finger
🖕	middle finger	hand-single-finger
👇	backhand index pointing down	hand-single-finger
☝️	index pointing up	hand-single-finger
🫵	index pointing at the viewer	hand-single-finger
👍	thumbs up	hand-fingers-closed
👎	thumbs down	hand-fingers-closed
✊	raised fist	hand-fingers-closed
👊	oncoming fist	hand-fingers-closed
🤛	left-facing fist	hand-fingers-closed
🤜	right-facing fist	hand-fingers-closed
👏	clapping hands	hands
🙌	raising hands	hands
🫶	heart hands	hands
👐	open hands	hands
🤲	palms up together	hands
🤝	handshake	hands
🙏	folded hands	hands
✍️	writing hand	hand-prop
💅	nail polish	hand-prop
🤳	selfie	hand-prop
💪	flexed biceps	body-parts
🦾	mechanical arm	body-parts
🦿	mechanical leg	body-parts
🦵	leg	body-parts
🦶	foot	body-parts
👂	ear	body-parts
🦻	ear with hearing aid	body-parts
👃	nose	body-parts
🧠	brain	body-parts
🫀	anatomical heart	body-parts
🫁	lungs	body-parts
🦷	tooth	body-parts
🦴	bone	body-parts
👀	eyes	body-parts
👁️	eye	body-parts
👅	tongue	body-parts
👄	mouth	body-parts
🫦	biting lip	body-parts
👶	baby	person
🧒	child	person
👦	boy	person
👧	girl	person
🧑	person	person
👱	person: blond hair	person
👨	man	person
🧔	person: beard	person
🧔‍♂️	man: beard	person
🧔‍♀️	woman: beard	person
👨‍🦰	man: red hair	person
👨‍🦱	man: curly hair	person
👨‍🦳	man: white hair	person
👨‍🦲	man: bald	person
👩	woman	person
👩‍🦰	woman: red hair	person
🧑‍🦰	person: red hair	person
👩‍🦱	woman: curly hair	person
🧑‍🦱	person: curly hair	person
👩‍🦳	woman: white hair	person
🧑‍🦳	person: white hair	person
👩‍🦲	woman: bald	person
🧑‍🦲	person: bald	person
👱‍♀️	woman: blond hair	person
👱‍♂️	man: blond hair	person
🧓	older person	person
👴	old man	person
👵	old woman	person
🙍	person frowning	person-gesture
🙍‍♂️	man frowning	person-gesture
🙍‍♀️	woman frowning	person-gesture
🙎	person pouting	person-gesture
🙎‍♂️	man pouting	person-gesture
🙎‍♀️	woman pouting	person-gesture
🙅	person gesturing NO	person-gesture
🙅‍♂️	man gesturing NO	person-gesture
🙅‍♀️	woman gesturing NO	person-gesture
🙆	person gesturing OK	person-gesture
🙆‍♂️	man gesturing OK	person-gesture
🙆‍♀️	woman gesturing OK	person-gesture
💁	person tipping hand	person-gesture
💁‍♂️	man tipping hand	person-gesture
💁‍♀️	woman tipping hand	person-gesture
🙋	person raising hand	person-gesture
🙋‍♂️	man raising hand	person-gesture
🙋‍♀️	woman raising hand	person-gesture
🧏	deaf person	person-gesture
🧏‍♂️	deaf man	person-gesture
🧏‍♀️	deaf woman	person-gesture
🙇	person bowing	person-gesture
🙇‍♂️	man bowing	person-gesture
🙇‍♀️	woman bowing	person-gesture
🤦	person facepalming	person-gesture
🤦‍♂️	man facepalming	person-gesture
🤦‍♀️	woman facepalming	person-gesture
🤷	person shrugging	person-gesture
🤷‍♂️	man shrugging	person-gesture
🤷‍♀️	woman shrugging	person-gesture
🧑‍⚕️	health worker	person-role
👨‍⚕️	man health worker	person-role
👩‍⚕️	woman health worker	person-role
🧑‍🎓	student	person-role
👨‍🎓	man student	person-role
👩‍🎓	woman student	person-role
🧑‍🏫	teacher	person-role
👨‍🏫	man teacher	person-role
👩‍🏫	woman teacher	person-role
🧑‍⚖️	judge	person-role
👨‍⚖️	man judge	person-role
👩‍⚖️	woman judge	person-role
🧑‍🌾	farmer	person-role
👨‍🌾	man farmer	person-role
👩‍🌾	woman farmer	person-role
🧑‍🍳	cook	person-role
👨‍🍳	man cook	person-role
👩‍🍳	woman cook	person-role
🧑‍🔧	mechanic	person-role
👨‍🔧	man mechanic	person-role
👩‍🔧	woman mechanic	person-role
🧑‍🏭	factory worker	person-role
👨‍🏭	man factory worker	person-role
👩‍🏭	woman factory worker	person-role
🧑‍💼	office worker	person-role
👨‍💼	man office worker	person-role
👩‍💼	woman office worker	person-role
🧑‍🔬	scientist	person-role
👨‍🔬	man scientist	person-role
👩‍🔬	woman scientist	person-role
🧑‍💻	technologist	person-role
👨‍💻	man technologist	person-role
👩‍💻	woman technologist	person-role
🧑‍🎤	singer	person-role
👨‍🎤	man singer	person-role
👩‍🎤	woman singer	person-role
🧑‍🎨	artist	person-role
👨‍🎨	man artist	person-role
👩‍🎨	woman artist	person-role
🧑‍✈️	pilot	person-role
👨‍✈️	man pilot	person-role
👩‍✈️	woman pilot	person-role
🧑‍🚀	astronaut	person-role
👨‍🚀	man astronaut	person-role
👩‍🚀	woman astronaut	person-role
🧑‍🚒	firefighter	person-role
👨‍🚒	man firefighter	person-role
👩‍🚒	woman firefighter	person-role
👮	police officer	person-role
👮‍♂️	man police officer	person-role
👮‍♀️	woman police officer	person-role
🕵️	detective	person-role
🕵️‍♂️	man detective	person-role
🕵️‍♀️	woman detective	person-role
💂	guard	person-role
💂‍♂️	man guard	person-role
💂‍♀️	woman guard	person-role
🥷	ninja	person-role
👷	construction worker	person-role
👷‍♂️	man construction worker	person-role
👷‍♀️	woman construction worker	person-role
🫅	person with crown	person-role
🤴	prince	person-role
👸	princess	person-role
👳	person wearing turban	person-role
👳‍♂️	man wearing turban	person-role
👳‍♀️	woman wearing turban	person-role
👲	person with skullcap	person-role
🧕	woman with headscarf	person-role
🤵	person in tuxedo	person-role
🤵‍♂️	man in tuxedo	person-role
🤵‍♀️	woman in tuxedo	person-role
👰	person with veil	person-role
👰‍♂️	man with veil	person-role
👰‍♀️	woman with veil	person-role
🤰	pregnant woman	person-role
🫃	pregnant man	person-role
🫄	pregnant person	person-role
🤱	breast-feeding	person-role
👩‍🍼	woman feeding baby	person-role
👨‍🍼	man feeding baby	person-role
🧑‍🍼	person feeding baby	person-role
👼	baby angel	person-fantasy
🎅	Santa Claus	person-fantasy
🤶	Mrs. Claus	person-fantasy
🧑‍🎄	Mx Claus	person-fantasy
🦸	superhero	person-fantasy
🦸‍♂️	man superhero	person-fantasy
🦸‍♀️	woman superhero	person-fantasy
🦹	supervillain	person-fantasy
🦹‍♂️	man supervillain	person-fantasy
🦹‍♀️	woman supervillain	person-fantasy
🧙	mage	person-fantasy
🧙‍♂️	man mage	person-fantasy
🧙‍♀️	woman mage	person-fantasy
🧚	fairy	person-fantasy
🧚‍♂️	man fairy	person-fantasy
🧚‍♀️	woman fairy	person-fantasy
🧛	vampire	person-fantasy
🧛‍♂️	man vampire	person-fantasy
🧛‍♀️	woman vampire	person-fantasy
🧜	merperson	person-fantasy
🧜‍♂️	merman	person-fantasy
🧜‍♀️	mermaid	person-fantasy
🧝	elf	person-fantasy
🧝‍♂️	man elf	person-fantasy
🧝‍♀️	woman elf	person-fantasy
🧞	genie	person-fantasy
🧞‍♂️	man genie	person-fantasy
🧞‍♀️	woman genie	person-fantasy
🧟	zombie	person-fantasy
🧟‍♂️	man zombie	person-fantasy
🧟‍♀️	woman zombie	person-fantasy
🧌	troll	person-fantasy
💆	person getting massage	person-activity
💆‍♂️	man getting massage	person-activity
💆‍♀️	woman getting massage	person-activity
💇	person getting haircut	person-activity
💇‍♂️	man getting haircut	person-activity
💇‍♀️	woman getting haircut	person-activity
🚶	person walking	person-activity
🚶‍♂️	man walking	person-activity
🚶‍♀️	woman walking	person-activity
🚶‍➡️	person walking facing right	person-activity
🚶‍♀️‍➡️	woman walking facing right	person-activity
🚶‍♂️‍➡️	man walking facing right	person-activity
🧍	person standing	person-activity
🧍‍♂️	man standing	person-activity
🧍‍♀️	woman standing	person-activity
🧎	person kneeling	person-activity
🧎‍♂️	man kneeling	person-activity
🧎‍♀️	woman kneeling	person-activity
🧎‍➡️	person kneeling facing right	person-activity
🧎‍♀️‍➡️	woman kneeling facing right	person-activity
🧎‍♂️‍➡️	man kneeling facing right	person-activity
🧑‍🦯	person with white cane	person-activity
🧑‍🦯‍➡️	person with white cane facing right	person-activity
👨‍🦯	man with white cane	person-activity
👨‍🦯‍➡️	man with white cane facing right	person-activity
👩‍🦯	woman with white cane	person-activity
👩‍🦯‍➡️	woman with white cane facing right	person-activity
🧑‍🦼	person in motorized wheelchair	person-activity
🧑‍🦼‍➡️	person in motorized wheelchair facing right	person-activity
👨‍🦼	man in motorized wheelchair	person-activity
👨‍🦼‍➡️	man in motorized wheelchair facing right	person-activity
👩‍🦼	woman in motorized wheelchair	person-activity
👩‍🦼‍➡️	woman in motorized wheelchair facing right	person-activity
🧑‍🦽	person in manual wheelchair	person-activity
🧑‍🦽‍➡️	person in manual wheelchair facing right	person-activity
👨‍🦽	man in manual wheelchair	person-activity
👨‍🦽‍➡️	man in manual wheelchair facing right	person-activity
👩‍🦽	woman in manual wheelchair	person-activity
👩‍🦽‍➡️	woman in manual wheelchair facing right	person-activity
🏃	person running	person-activity
🏃‍♂️	man running	person-activity
🏃‍♀️	woman running	person-activity
🏃‍➡️	person running facing right	person-activity
🏃‍♀️‍➡️	woman running facing right	person-activity
🏃‍♂️‍➡️	man running facing right	person-activity
💃	woman dancing	person-activity
🕺	man dancing	person-activity
🕴️	person in suit levitating	person-activity
👯	people with bunny ears	person-activity
👯‍♂️	men with bunny ears	person-activity
👯‍♀️	women with bunny ears	person-activity
🧖	person in steamy room	person-activity
🧖‍♂️	man in steamy room	person-activity
🧖‍♀️	woman in steamy room	person-activity
🧗	person climbing	person-activity
🧗‍♂️	man climbing	person-activity
🧗‍♀️	woman climbing	person-activity
🤺	person fencing	person-sport
🏇	horse racing	person-sport
⛷️	skier	person-sport
🏂	snowboarder	person-sport
🏌️	person golfing	person-sport
🏌️‍♂️	man golfing	person-sport
🏌️‍♀️	woman golfing	person-sport
🏄	person surfing	person-sport
🏄‍♂️	man surfing	person-sport
🏄‍♀️	woman surfing	person-sport
🚣	person rowing boat	person-sport
🚣‍♂️	man rowing boat	person-sport
🚣‍♀️	woman rowing boat	person-sport
🏊	person swimming	person-sport
🏊‍♂️	man swimming	person-sport
🏊‍♀️	woman swimming	person-sport
⛹️	person bouncing ball	person-sport
⛹️‍♂️	man bouncing ball	person-sport
⛹️‍♀️	woman bouncing ball	person-sport
🏋️	person lifting weights	person-sport
🏋️‍♂️	man lifting weights	person-sport
🏋️‍♀️	woman lifting weights	person-sport
🚴	person biking	person-sport
🚴‍♂️	man biking	person-sport
🚴‍♀️	woman biking	person-sport
🚵	person mountain biking	person-sport
🚵‍♂️	man mountain biking	person-sport
🚵‍♀️	woman mountain biking	person-sport
🤸	person cartwheeling	person-sport
🤸‍♂️	man cartwheeling	person-sport
🤸‍♀️	woman cartwheeling	person-sport
🤼	people wrestling	person-sport
🤼‍♂️	men wrestling	person-sport
🤼‍♀️	women wrestling	person-sport
🤽	person playing water polo	person-sport
🤽‍♂️	man playing water polo	person-sport
🤽‍♀️	woman playing water polo	person-sport
🤾	person playing handball	person-sport
🤾‍♂️	man playing handball	person-sport
🤾‍♀️	woman playing handball	person-sport
🤹	person juggling	person-sport
🤹‍♂️	man juggling	person-sport
🤹‍♀️	woman juggling	person-sport
🧘	person in lotus position	person-resting
🧘‍♂️	man in lotus position	person-resting
🧘‍♀️	woman in lotus position	person-resting
🛀	person taking bath	person-resting
🛌	person in bed	person-resting
🧑‍🤝‍🧑	people holding hands	family
👭	women holding hands	family
👫	woman and man holding hands	family
👬	men holding hands	family
💏	kiss	family
👩‍❤️‍💋‍👨	kiss: woman, man	family
👨‍❤️‍💋‍👨	kiss: man, man	family
👩‍❤️‍💋‍👩	kiss: woman, woman	family
💑	couple with heart	family
👩‍❤️‍👨	couple with heart: woman, man	family
👨‍❤️‍👨	couple with heart: man, man	family
👩‍❤️‍👩	couple with heart: woman, woman	family
👨‍👩‍👦	family: man, woman, boy	family
👨‍👩‍👧	family: man, woman, girl	family
👨‍👩‍👧‍👦	family: man, woman, girl, boy	family
👨‍👩‍👦‍👦	family: man, woman, boy, boy	family
👨‍👩‍👧‍👧	family: man, woman, girl, girl	family
👨‍👨‍👦	family: man, man, boy	family
👨‍👨‍👧	family: man, man, girl	family
👨‍👨‍👧‍👦	family: man, man, girl, boy	family
👨‍👨‍👦‍👦	family: man, man, boy, boy	family
👨‍👨‍👧‍👧	family: man, man, girl, girl	family
👩‍👩‍👦	family: woman, woman, boy	family
👩‍👩‍👧	family: woman, woman, girl	family
👩‍👩‍👧‍👦	family: woman, woman, girl, boy	family
👩‍👩‍👦‍👦	family: woman, woman, boy, boy	family
👩‍👩‍👧‍👧	family: woman, woman, girl, girl	family
👨‍👦	family: man, boy	family
👨‍👦‍👦	family: man, boy, boy	family
👨‍👧	family: man, girl	family
👨‍👧‍👦	family: man, girl, boy	family
👨‍👧‍👧	family: man, girl, girl	family
👩‍👦	family: woman, boy	family
👩‍👦‍👦	family: woman, boy, boy	family
👩‍👧	family: woman, girl	family
👩‍👧‍👦	family: woman, girl, boy	family
👩‍👧‍👧	family: woman, girl, girl	family
🗣️	speaking head	person-symbol
👤	bust in silhouette	person-symbol
👥	busts in silhouette	person-symbol
🫂	people hugging	person-symbol
👪	family	person-symbol
🧑‍🧑‍🧒	family: adult, adult, child	person-symbol
🧑‍🧑‍🧒‍🧒	family: adult, adult, child, child	person-symbol
🧑‍🧒	family: adult, child	person-symbol
🧑‍🧒‍🧒	family: adult, child, child	person-symbol
👣	footprints	person-symbol
🐵	monkey face	animal-mammal
🐒	monkey	animal-mammal
🦍	gorilla	animal-mammal
🦧	orangutan	animal-mammal
🐶	dog face	animal-mammal
🐕	dog	animal-mammal
🦮	guide dog	animal-mammal
🐕‍🦺	service dog	animal-mammal
🐩	poodle	animal-mammal
🐺	wolf	animal-mammal
🦊	fox	animal-mammal
🦝	raccoon	animal-mammal
🐱	cat face	animal-mammal
🐈	cat	animal-mammal
🐈‍⬛	black cat	animal-mammal
🦁	lion	animal-mammal
🐯	tiger face	animal-mammal
🐅	tiger	animal-mammal
🐆	leopard	animal-mammal
🐴	horse face	animal-mammal
🫎	moose	animal-mammal
🫏	donkey	animal-mammal
🐎	horse	animal-mammal
🦄	unicorn	animal-mammal
🦓	zebra	animal-mammal
🦌	deer	animal-mammal
🦬	bison	animal-mammal
🐮	cow face	animal-mammal
🐂	ox	animal-mammal
🐃	water buffalo	animal-mammal
🐄	cow	animal-mammal
🐷	pig face	animal-mammal
🐖	pig	animal-mammal
🐗	boar	animal-mammal
🐽	pig nose	animal-mammal
🐏	ram	animal-mammal
🐑	ewe	animal-mammal
🐐	goat	animal-mammal
🐪	camel	animal-mammal
🐫	two-hump camel	animal-mammal
🦙	llama	animal-mammal
🦒	giraffe	animal-mammal
🐘	elephant	animal-mammal
🦣	mammoth	animal-mammal
🦏	rhinoceros	animal-mammal
🦛	hippopotamus	animal-mammal
🐭	mouse face	animal-mammal
🐁	mouse	animal-mammal
🐀	rat	animal-mammal
🐹	hamster	animal-mammal
🐰	rabbit face	animal-mammal
🐇	rabbit	animal-mammal
🐿️	chipmunk	animal-mammal
🦫	beaver	animal-mammal
🦔	hedgehog	animal-mammal
🦇	bat	animal-mammal
🐻	bear	animal-mammal
🐻‍❄️	polar bear	animal-mammal
🐨	koala	animal-mammal
🐼	panda	animal-mammal
🦥	sloth	animal-mammal
🦦	otter	animal-mammal
🦨	skunk	animal-mammal
🦘	kangaroo	animal-mammal
🦡	badger	animal-mammal
🐾	paw prints	animal-mammal
🦃	turkey	animal-bird
🐔	chicken	animal-bird
🐓	rooster	animal-bird
🐣	hatching chick	animal-bird
🐤	baby chick	animal-bird
🐥	front-facing baby chick	animal-bird
🐦	bird	animal-bird
🐧	penguin	animal-bird
🕊️	dove	animal-bird
🦅	eagle	animal-bird
🦆	duck	animal-bird
🦢	swan	animal-bird
🦉	owl	animal-bird
🦤	dodo	animal-bird
🪶	feather	animal-bird
🦩	flamingo	animal-bird
🦚	peacock	animal-bird
🦜	parrot	animal-bird
🪽	wing	animal-bird
🐦‍⬛	black bird	animal-bird
🪿	goose	animal-bird
🐦‍🔥	phoenix	animal-bird
🐸	frog	animal-amphibian
🐊	crocodile	animal-reptile
🐢	turtle	animal-reptile
🦎	lizard	animal-reptile
🐍	snake	animal-reptile
🐲	dragon face	animal-reptile
🐉	dragon	animal-reptile
🦕	sauropod	animal-reptile
🦖	T-Rex	animal-reptile
🐳	spouting whale	animal-marine
🐋	whale	animal-marine
🐬	dolphin	animal-marine
🦭	seal	animal-marine
🐟	fish	animal-marine
🐠	tropical fish	animal-marine
🐡	blowfish	animal-marine
🦈	shark	animal-marine
🐙	octopus	animal-marine
🐚	spiral shell	animal-marine
🪸	coral	animal-marine
🪼	jellyfish	animal-marine
🦀	crab	animal-marine
🦞	lobster	animal-marine
🦐	shrimp	animal-marine
🦑	squid	animal-marine
🦪	oyster	animal-marine
🐌	snail	animal-bug
🦋	butterfly	animal-bug
🐛	bug	animal-bug
🐜	ant	animal-bug
🐝	honeybee	animal-bug
🪲	beetle	animal-bug
🐞	lady beetle	animal-bug
🦗	cricket	animal-bug
🪳	cockroach	animal-bug
🕷️	spider	animal-bug
🕸️	spider web	animal-bug
🦂	scorpion	animal-bug
🦟	mosquito	animal-bug
🪰	fly	animal-bug
🪱	worm	animal-bug
🦠	microbe	animal-bug
💐	bouquet	plant-flower
🌸	cherry blossom	plant-flower
💮	white flower	plant-flower
🪷	lotus	plant-flower
🏵️	rosette	plant-flower
🌹	rose	plant-flower
🥀	wilted flower	plant-flower
🌺	hibiscus	plant-flower
🌻	sunflower	plant-flower
🌼	blossom	plant-flower
🌷	tulip	plant-flower
🪻	hyacinth	plant-flower
🌱	seedling	plant-other
🪴	potted plant	plant-other
🌲	evergreen tree	plant-other
🌳	deciduous tree	plant-other
🌴	palm tree	plant-other
🌵	cactus	plant-other
🌾	sheaf of rice	plant-other
🌿	herb	plant-other
☘️	shamrock	plant-other
🍀	four leaf clover	plant-other
🍁	maple leaf	plant-other
🍂	fallen leaf	plant-other
🍃	leaf fluttering in wind	plant-other
🪹	empty nest	plant-other
🪺	nest with eggs	plant-other
🍄	mushroom	plant-other
🍇	grapes	food-fruit
🍈	melon	food-fruit
🍉	watermelon	food-fruit
🍊	tangerine	food-fruit
🍋	lemon	food-fruit
🍋‍🟩	lime	food-fruit
🍌	banana	food-fruit
🍍	pineapple	food-fruit
🥭	mango	food-fruit
🍎	red apple	food-fruit
🍏	green apple	food-fruit
🍐	pear	food-fruit
🍑	peach	food-fruit
🍒	cherries	food-fruit
🍓	strawberry	food-fruit
🫐	blueberries	food-fruit
🥝	kiwi fruit	food-fruit
🍅	tomato	food-fruit
🫒	olive	food-fruit
🥥	coconut	food-fruit
🥑	avocado	food-vegetable
🍆	eggplant	food-vegetable
🥔	potato	food-vegetable
🥕	carrot	food-vegetable
🌽	ear of corn	food-vegetable
🌶️	hot pepper	food-vegetable
🫑	bell pepper	food-vegetable
🥒	cucumber	food-vegetable
🥬	leafy green	food-vegetable
🥦	broccoli	food-vegetable
🧄	garlic	food-vegetable
🧅	onion	food-vegetable
🥜	peanuts	food-vegetable
🫘	beans	food-vegetable
🌰	chestnut	food-vegetable
🫚	ginger root	food-vegetable
🫛	pea pod	food-vegetable
🍄‍🟫	brown mushroom	food-vegetable
🍞	bread	food-prepared
🥐	croissant	food-prepared
🥖	baguette bread	food-prepared
🫓	flatbread	food-prepared
🥨	pretzel	food-prepared
🥯	bagel	food-prepared
🥞	pancakes	food-prepared
🧇	waffle	food-prepared
🧀	cheese wedge	food-prepared
🍖	meat on bone	food-prepared
🍗	poultry leg	food-prepared
🥩	cut of meat	food-prepared
🥓	bacon	food-prepared
🍔	hamburger	food-prepared
🍟	french fries	food-prepared
🍕	pizza	food-prepared
🌭	hot dog	food-prepared
🥪	sandwich	food-prepared
🌮	taco	food-prepared
🌯	burrito	food-prepared
🫔	tamale	food-prepared
🥙	stuffed flatbread	food-prepared
🧆	falafel	food-prepared
🥚	egg	food-prepared
🍳	cooking	food-prepared
🥘	shallow pan of food	food-prepared
🍲	pot of food	food-prepared
🫕	fondue	food-prepared
🥣	bowl with spoon	food-prepared
🥗	green salad	food-prepared
🍿	popcorn	food-prepared
🧈	butter	food-prepared
🧂	salt	food-prepared
🥫	canned food	food-prepared
🍱	bento box	food-asian
🍘	rice cracker	food-asian
🍙	rice ball	food-asian
🍚	cooked rice	food-asian
🍛	curry rice	food-asian
🍜	steaming bowl	food-asian
🍝	spaghetti	food-asian
🍠	roasted sweet potato	food-asian
🍢	oden	food-asian
🍣	sushi	food-asian
🍤	fried shrimp	food-asian
🍥	fish cake with swirl	food-asian
🥮	moon cake	food-asian
🍡	dango	food-asian
🥟	dumpling	food-asian
🥠	fortune cookie	food-asian
🥡	takeout box	food-asian
🍦	soft ice cream	food-sweet
🍧	shaved ice	food-sweet
🍨	ice cream	food-sweet
🍩	doughnut	food-sweet
🍪	cookie	food-sweet
🎂	birthday cake	food-sweet
🍰	shortcake	food-sweet
🧁	cupcake	food-sweet
🥧	pie	food-sweet
🍫	chocolate bar	food-sweet
🍬	candy	food-sweet
🍭	lollipop	food-sweet
🍮	custard	food-sweet
🍯	honey pot	food-sweet
🍼	baby bottle	drink
🥛	glass of milk	drink
☕	hot beverage	drink
🫖	teapot	drink
🍵	teacup without handle	drink
🍶	sake	drink
🍾	bottle with popping cork	drink
🍷	wine glass	drink
🍸	cocktail glass	drink
🍹	tropical drink	drink
🍺	beer mug	drink
🍻	clinking beer mugs	drink
🥂	clinking glasses	drink
🥃	tumbler glass	drink
🫗	pouring liquid	drink
🥤	cup with straw	drink
🧋	bubble tea	drink
🧃	beverage box	drink
🧉	mate	drink
🧊	ice	drink
🥢	chopsticks	dishware
🍽️	fork and knife with plate	dishware
🍴	fork and knife	dishware
🥄	spoon	dishware
🔪	kitchen knife	dishware
🫙	jar	dishware
🏺	amphora	dishware
🌍	globe showing Europe-Africa	place-map
🌎	globe showing Americas	place-map
🌏	globe showing Asia-Australia	place-map
🌐	globe with meridians	place-map
🗺️	world map	place-map
🗾	map of Japan	place-map
🧭	compass	place-map
🏔️	snow-capped mountain	place-geographic
⛰️	mountain	place-geographic
🌋	volcano	place-geographic
🗻	mount fuji	place-geographic
🏕️	camping	place-geographic
🏖️	beach with umbrella	place-geographic
🏜️	desert	place-geographic
🏝️	desert island	place-geographic
🏞️	national park	place-geographic
🏟️	stadium	place-building
🏛️	classical building	place-building
🏗️	building construction	place-building
🧱	brick	place-building
🪨	rock	place-building
🪵	wood	place-building
🛖	hut	place-building
🏘️	houses	place-building
🏚️	derelict house	place-building
🏠	house	place-building
🏡	house with garden	place-building
🏢	office building	place-building
🏣	Japanese post office	place-building
🏤	post office	place-building
🏥	hospital	place-building
🏦	bank	place-building
🏨	hotel	place-building
🏩	love hotel	place-building
🏪	convenience store	place-building
🏫	school	place-building
🏬	department store	place-building
🏭	factory	place-building
🏯	Japanese castle	place-building
🏰	castle	place-building
💒	wedding	place-building
🗼	Tokyo tower	place-building
🗽	Statue of Liberty	place-building
⛪	church	place-religious
🕌	mosque	place-religious
🛕	hindu temple	place-religious
🕍	synagogue	place-religious
⛩️	shinto shrine	place-religious
🕋	kaaba	place-religious
⛲	fountain	place-other
⛺	tent	place-other
🌁	foggy	place-other
🌃	night with stars	place-other
🏙️	cityscape	place-other
🌄	sunrise over mountains	place-other
🌅	sunrise	place-other
🌆	cityscape at dusk	place-other
🌇	sunset	place-other
🌉	bridge at night	place-other
♨️	hot springs	place-other
🎠	carousel horse	place-other
🛝	playground slide	place-other
🎡	ferris wheel	place-other
🎢	roller coaster	place-other
💈	barber pole	place-other
🎪	circus tent	place-other
🚂	locomotive	transport-ground
🚃	railway car	transport-ground
🚄	high-speed train	transport-ground
🚅	bullet train	transport-ground
🚆	train	transport-ground
🚇	metro	transport-ground
🚈	light rail	transport-ground
🚉	station	transport-ground
🚊	tram	transport-ground
🚝	monorail	transport-ground
🚞	mountain railway	transport-ground
🚋	tram car	transport-ground
🚌	bus	transport-ground
🚍	oncoming bus	transport-ground
🚎	trolleybus	transport-ground
🚐	minibus	transport-ground
🚑	ambulance	transport-ground
🚒	fire engine	transport-ground
🚓	police car	transport-ground
🚔	oncoming police car	transport-ground
🚕	taxi	transport-ground
🚖	oncoming taxi	transport-ground
🚗	automobile	transport-ground
🚘	oncoming automobile	transport-ground
🚙	sport utility vehicle	transport-ground
🛻	pickup truck	transport-ground
🚚	delivery truck	transport-ground
🚛	articulated lorry	transport-ground
🚜	tractor	transport-ground
🏎️	racing car	transport-ground
🏍️	motorcycle	transport-ground
🛵	motor scooter	transport-ground
🦽	manual wheelchair	transport-ground
🦼	motorized wheelchair	transport-ground
🛺	auto rickshaw	transport-ground
🚲	bicycle	transport-ground
🛴	kick scooter	transport-ground
🛹	skateboard	transport-ground
🛼	roller skate	transport-ground
🚏	bus stop	transport-ground
🛣️	motorway	transport-ground
🛤️	railway track	transport-ground
🛢️	oil drum	transport-ground
⛽	fuel pump	transport-ground
🛞	wheel	transport-ground
🚨	police car light	transport-ground
🚥	horizontal traffic light	transport-ground
🚦	vertical traffic light	transport-ground
🛑	stop sign	transport-ground
🚧	construction	transport-ground
⚓	anchor	transport-water
🛟	ring buoy	transport-water
⛵	sailboat	transport-water
🛶	canoe	transport-water
🚤	speedboat	transport-water
🛳️	passenger ship	transport-water
⛴️	ferry	transport-water
🛥️	motor boat	transport-water
🚢	ship	transport-water
✈️	airplane	transport-air
🛩️	small airplane	transport-air
🛫	airplane departure	transport-air
🛬	airplane arrival	transport-air
🪂	parachute	transport-air
💺	seat	transport-air
🚁	helicopter	transport-air
🚟	suspension railway	transport-air
🚠	mountain cableway	transport-air
🚡	aerial tramway	transport-air
🛰️	satellite	transport-air
🚀	rocket	transport-air
🛸	flying saucer	transport-air
🛎️	bellhop bell	hotel
🧳	luggage	hotel
⌛	hourglass done	time
⏳	hourglass not done	time
⌚	watch	time
⏰	alarm clock	time
⏱️	stopwatch	time
⏲️	timer clock	time
🕰️	mantelpiece clock	time
🕛	twelve o’clock	time
🕧	twelve-thirty	time
🕐	one o’clock	time
🕜	one-thirty	time
🕑	two o’clock	time
🕝	two-thirty	time
🕒	three o’clock	time
🕞	three-thirty	time
🕓	four o’clock	time
🕟	four-thirty	time
🕔	five o’clock	time
🕠	five-thirty	time
🕕	six o’clock	time
🕡	six-thirty	time
🕖	seven o’clock	time
🕢	seven-thirty	time
🕗	eight o’clock	time
🕣	eight-thirty	time
🕘	nine o’clock	time
🕤	nine-thirty	time
🕙	ten o’clock	time
🕥	ten-thirty	time
🕚	eleven o’clock	time
🕦	eleven-thirty	time
🌑	new moon	sky & weather
🌒	waxing crescent moon	sky & weather
🌓	first quarter moon	sky & weather
🌔	waxing gibbous moon	sky & weather
🌕	full moon	sky & weather
🌖	waning gibbous moon	sky & weather
🌗	last quarter moon	sky & weather
🌘	waning crescent moon	sky & weather
🌙	crescent moon	sky & weather
🌚	new moon face	sky & weather
🌛	first quarter moon face	sky & weather
🌜	last quarter moon face	sky & weather
🌡️	thermometer	sky & weather
☀️	sun	sky & weather
🌝	full moon face	sky & weather
🌞	sun with face	sky & weather
🪐	ringed planet	sky & weather
⭐	star	sky & weather
🌟	glowing star	sky & weather
🌠	shooting star	sky & weather
🌌	milky way	sky & weather
☁️	cloud	sky & weather
⛅	sun behind cloud	sky & weather
⛈️	cloud with lightning and rain	sky & weather
🌤️	sun behind small cloud	sky & weather
🌥️	sun behind large cloud	sky & weather
🌦️	sun behind rain cloud	sky & weather
🌧️	cloud with rain	sky & weather
🌨️	cloud with snow	sky & weather
🌩️	cloud with lightning	sky & weather
🌪️	tornado	sky & weather
🌫️	fog	sky & weather
🌬️	wind face	sky & weather
🌀	cyclone	sky & weather
🌈	rainbow	sky & weather
🌂	closed umbrella	sky & weather
☂️	umbrella	sky & weather
☔	umbrella with rain drops	sky & weather
⛱️	umbrella on ground	sky & weather
⚡	high voltage	sky & weather
❄️	snowflake	sky & weather
☃️	snowman	sky & weather
⛄	snowman without snow	sky & weather
☄️	comet	sky & weather
🔥	fire	sky & weather
💧	droplet	sky & weather
🌊	water wave	sky & weather
🎃	jack-o-lantern	event
🎄	Christmas tree	event
🎆	fireworks	event
🎇	sparkler	event
🧨	firecracker	event
✨	sparkles	event
🎈	balloon	event
🎉	party popper	event
🎊	confetti ball	event
🎋	tanabata tree	event
🎍	pine decoration	event
🎎	Japanese dolls	event
🎏	carp streamer	event
🎐	wind chime	event
🎑	moon viewing ceremony	event
🧧	red envelope	event
🎀	ribbon	event
🎁	wrapped gift	event
🎗️	reminder ribbon	event
🎟️	admission tickets	event
🎫	ticket	event
🎖️	military medal	award-medal
🏆	trophy	award-medal
🏅	sports medal	award-medal
🥇	1st place medal	award-medal
🥈	2nd place medal	award-medal
🥉	3rd place medal	award-medal
⚽	soccer ball	sport
⚾	baseball	sport
🥎	softball	sport
🏀	basketball	sport
🏐	volleyball	sport
🏈	american football	sport
🏉	rugby football	sport
🎾	tennis	sport
🥏	flying disc	sport
🎳	bowling	sport
🏏	cricket game	sport
🏑	field hockey	sport
🏒	ice hockey	sport
🥍	lacrosse	sport
🏓	ping pong	sport
🏸	badminton	sport
🥊	boxing glove	sport
🥋	martial arts uniform	sport
🥅	goal net	sport
⛳	flag in hole	sport
⛸️	ice skate	sport
🎣	fishing pole	sport
🤿	diving mask	sport
🎽	running shirt	sport
🎿	skis	sport
🛷	sled	sport
🥌	curling stone	sport
🎯	bullseye	game
🪀	yo-yo	game
🪁	kite	game
🔫	water pistol	game
🎱	pool 8 ball	game
🔮	crystal ball	game
🪄	magic wand	game
🎮	video game	game
🕹️	joystick	game
🎰	slot machine	game
🎲	game die	game
🧩	puzzle piece	game
🧸	teddy bear	game
🪅	piñata	game
🪩	mirror ball	game
🪆	nesting dolls	game
♠️	spade suit	game
♥️	heart suit	game
♦️	diamond suit	game
♣️	club suit	game
♟️	chess pawn	game
🃏	joker	game
🀄	mahjong red dragon	game
🎴	flower playing cards	game
🎭	performing arts	arts & crafts
🖼️	framed picture	arts & crafts
🎨	artist palette	arts & crafts
🧵	thread	arts & crafts
🪡	sewing needle	arts & crafts
🧶	yarn	arts & crafts
🪢	knot	arts & crafts
👓	glasses	clothing
🕶️	sunglasses	clothing
🥽	goggles	clothing
🥼	lab coat	clothing
🦺	safety vest	clothing
👔	necktie	clothing
👕	t-shirt	clothing
👖	jeans	clothing
🧣	scarf	clothing
🧤	gloves	clothing
🧥	coat	clothing
🧦	socks	clothing
👗	dress	clothing
👘	kimono	clothing
🥻	sari	clothing
🩱	one-piece swimsuit	clothing
🩲	briefs	clothing
🩳	shorts	clothing
👙	bikini	clothing
👚	woman’s clothes	clothing
🪭	folding hand fan	clothing
👛	purse	clothing
👜	handbag	clothing
👝	clutch bag	clothing
🛍️	shopping bags	clothing
🎒	backpack	clothing
🩴	thong sandal	clothing
👞	man’s shoe	clothing
👟	running shoe	clothing
🥾	hiking boot	clothing
🥿	flat shoe	clothing
👠	high-heeled shoe	clothing
👡	woman’s sandal	clothing
🩰	ballet shoes	clothing
👢	woman’s boot	clothing
🪮	hair pick	clothing
👑	crown	clothing
👒	woman’s hat	clothing
🎩	top hat	clothing
🎓	graduation cap	clothing
🧢	billed cap	clothing
🪖	military helmet	clothing
⛑️	rescue worker’s helmet	clothing
📿	prayer beads	clothing
💄	lipstick	clothing
💍	ring	clothing
💎	gem stone	clothing
🔇	muted speaker	sound
🔈	speaker low volume	sound
🔉	speaker medium volume	sound
🔊	speaker high volume	sound
📢	loudspeaker	sound
📣	megaphone	sound
📯	postal horn	sound
🔔	bell	sound
🔕	bell with slash	sound
🎼	musical score	music
🎵	musical note	music
🎶	musical notes	music
🎙️	studio microphone	music
🎚️	level slider	music
🎛️	control knobs	music
🎤	microphone	music
🎧	headphone	music
📻	radio	music
🎷	saxophone	musical-instrument
🎺	trumpet	musical-instrument
🪗	accordion	musical-instrument
🎸	guitar	musical-instrument
🎹	musical keyboard	musical-instrument
🎻	violin	musical-instrument
🪕	banjo	musical-instrument
🥁	drum	musical-instrument
🪘	long drum	musical-instrument
🪇	maracas	musical-instrument
🪈	flute	musical-instrument
📱	mobile phone	phone
📲	mobile phone with arrow	phone
☎️	telephone	phone
📞	telephone receiver	phone
📟	pager	phone
📠	fax machine	phone
🔋	battery	computer
🪫	low battery	computer
🔌	electric plug	computer
💻	laptop	computer
🖥️	desktop computer	computer
🖨️	printer	computer
⌨️	keyboard	computer
🖱️	computer mouse	computer
🖲️	trackball	computer
💽	computer disk	computer
💾	floppy disk	computer
💿	optical disk	computer
📀	dvd	computer
🧮	abacus	computer
🎥	movie camera	light & video
🎞️	film frames	light & video
📽️	film projector	light & video
🎬	clapper board	light & video
📺	television	light & video
📷	camera	light & video
📸	camera with flash	light & video
📹	video camera	light & video
📼	videocassette	light & video
🔍	magnifying glass tilted left	light & video
🔎	magnifying glass tilted right	light & video
🕯️	candle	light & video
💡	light bulb	light & video
🔦	flashlight	light & video
🏮	red paper lantern	light & video
🪔	diya lamp	light & video
📔	notebook with decorative cover	book-paper
📕	closed book	book-paper
📖	open book	book-paper
📗	green book	book-paper
📘	blue book	book-paper
📙	orange book	book-paper
📚	books	book-paper
📓	notebook	book-paper
📒	ledger	book-paper
📃	page with curl	book-paper
📜	scroll	book-paper
📄	page facing up	book-paper
📰	newspaper	book-paper
🗞️	rolled-up newspaper	book-paper
📑	bookmark tabs	book-paper
🔖	bookmark	book-paper
🏷️	label	book-paper
🪙	coin	money
💰	money bag	money
💴	yen banknote	money
💵	dollar banknote	money
💶	euro banknote	money
💷	pound banknote	money
💸	money with wings	money
💳	credit card	money
🧾	receipt	money
💹	chart increasing with yen	money
✉️	envelope	mail
📧	e-mail	mail
📨	incoming envelope	mail
📩	envelope with arrow	mail
📤	outbox tray	mail
📥	inbox tray	mail
📦	package	mail
📫	closed mailbox with raised flag	mail
📪	closed mailbox with lowered flag	mail
📬	open mailbox with raised flag	mail
📭	open mailbox with lowered flag	mail
📮	postbox	mail
🗳️	ballot box with ballot	mail
✏️	pencil	writing
✒️	black nib	writing
🖋️	fountain pen	writing
🖊️	pen	writing
🖌️	paintbrush	writing
🖍️	crayon	writing
📝	memo	writing
💼	briefcase	office
📁	file folder	office
📂	open file folder	office
🗂️	card index dividers	office
📅	calendar	office
📆	tear-off calendar	office
🗒️	spiral notepad	office
🗓️	spiral calendar	office
📇	card index	office
📈	chart increasing	office
📉	chart decreasing	office
📊	bar chart	office
📋	clipboard	office
📌	pushpin	office
📍	round pushpin	office
📎	paperclip	office
🖇️	linked paperclips	office
📏	straight ruler	office
📐	triangular ruler	office
✂️	scissors	office
🗃️	card file box	office
🗄️	file cabinet	office
🗑️	wastebasket	office
🔒	locked	lock
🔓	unlocked	lock
🔏	locked with pen	lock
🔐	locked with key	lock
🔑	key	lock
🗝️	old key	lock
🔨	hammer	tool
🪓	axe	tool
⛏️	pick	tool
⚒️	hammer and pick	tool
🛠️	hammer and wrench	tool
🗡️	dagger	tool
⚔️	crossed swords	tool
💣	bomb	tool
🪃	boomerang	tool
🏹	bow and arrow	tool
🛡️	shield	tool
🪚	carpentry saw	tool
🔧	wrench	tool
🪛	screwdriver	tool
🔩	nut and bolt	tool
⚙️	gear	tool
🗜️	clamp	tool
⚖️	balance scale	tool
🦯	white cane	tool
🔗	link	tool
⛓️‍💥	broken chain	tool
⛓️	chains	tool
🪝	hook	tool
🧰	toolbox	tool
🧲	magnet	tool
🪜	ladder	tool
⚗️	alembic	science
🧪	test tube	science
🧫	petri dish	science
🧬	dna	science
🔬	microscope	science
🔭	telescope	science
📡	satellite antenna	science
💉	syringe	medical
🩸	drop of blood	medical
💊	pill	medical
🩹	adhesive bandage	medical
🩼	crutch	medical
🩺	stethoscope	medical
🩻	x-ray	medical
🚪	door	household
🛗	elevator	household
🪞	mirror	household
🪟	window	household
🛏️	bed	household
🛋️	couch and lamp	household
🪑	chair	household
🚽	toilet	household
🪠	plunger	household
🚿	shower	household
🛁	bathtub	household
🪤	mouse trap	household
🪒	razor	household
🧴	lotion bottle	household
🧷	safety pin	household
🧹	broom	household
🧺	basket	household
🧻	roll of paper	household
🪣	bucket	household
🧼	soap	household
🫧	bubbles	household
🪥	toothbrush	household
🧽	sponge	household
🧯	fire extinguisher	household
🛒	shopping cart	household
🚬	cigarette	other-object
⚰️	coffin	other-object
🪦	headstone	other-object
⚱️	funeral urn	other-object
🧿	nazar amulet	other-object
🪬	hamsa	other-object
🗿	moai	other-object
🪧	placard	other-object
🪪	identification card	other-object
🏧	ATM sign	transport-sign
🚮	litter in bin sign	transport-sign
🚰	potable water	transport-sign
♿	wheelchair symbol	transport-sign
🚹	men’s room	transport-sign
🚺	women’s room	transport-sign
🚻	restroom	transport-sign
🚼	baby symbol	transport-sign
🚾	water closet	transport-sign
🛂	passport control	transport-sign
🛃	customs	transport-sign
🛄	baggage claim	transport-sign
🛅	left luggage	transport-sign
⚠️	warning	warning
🚸	children crossing	warning
⛔	no entry	warning
🚫	prohibited	warning
🚳	no bicycles	warning
🚭	no smoking	warning
🚯	no littering	warning
🚱	non-potable water	warning
🚷	no pedestrians	warning
📵	no mobile phones	warning
🔞	no one under eighteen	warning
☢️	radioactive	warning
☣️	biohazard	warning
⬆️	up arrow	arrow
↗️	up-right arrow	arrow
➡️	right arrow	arrow
↘️	down-right arrow	arrow
⬇️	down arrow	arrow
↙️	down-left arrow	arrow
⬅️	left arrow	arrow
↖️	up-left arrow	arrow
↕️	up-down arrow	arrow
↔️	left-right arrow	arrow
↩️	right arrow curving left	arrow
↪️	left arrow curving right	arrow
⤴️	right arrow curving up	arrow
⤵️	right arrow curving down	arrow
🔃	clockwise vertical arrows	arrow
🔄	counterclockwise arrows button	arrow
🔙	BACK arrow	arrow
🔚	END arrow	arrow
🔛	ON! arrow	arrow
🔜	SOON arrow	arrow
🔝	TOP arrow	arrow
🛐	place of worship	religion
⚛️	atom symbol	religion
🕉️	om	religion
✡️	star of David	religion
☸️	wheel of dharma	religion
☯️	yin yang	religion
✝️	latin cross	religion
☦️	orthodox cross	religion
☪️	star and crescent	religion
☮️	peace symbol	religion
🕎	menorah	religion
🔯	dotted six-pointed star	religion
🪯	khanda	religion
♈	Aries	zodiac
♉	Taurus	zodiac
♊	Gemini	zodiac
♋	Cancer	zodiac
♌	Leo	zodiac
♍	Virgo	zodiac
♎	Libra	zodiac
♏	Scorpio	zodiac
♐	Sagittarius	zodiac
♑	Capricorn	zodiac
♒	Aquarius	zodiac
♓	Pisces	zodiac
⛎	Ophiuchus	zodiac
🔀	shuffle tracks button	av-symbol
🔁	repeat button	av-symbol
🔂	repeat single button	av-symbol
▶️	play button	av-symbol
⏩	fast-forward button	av-symbol
⏭️	next track button	av-symbol
⏯️	play or pause button	av-symbol
◀️	reverse button	av-symbol
⏪	fast reverse button	av-symbol
⏮️	last track button	av-symbol
🔼	upwards button	av-symbol
⏫	fast up button	av-symbol
🔽	downwards button	av-symbol
⏬	fast down button	av-symbol
⏸️	pause button	av-symbol
⏹️	stop button	av-symbol
⏺️	record button	av-symbol
⏏️	eject button	av-symbol
🎦	cinema	av-symbol
🔅	dim button	av-symbol
🔆	bright button	av-symbol
📶	antenna bars	av-symbol
🛜	wireless	av-symbol
📳	vibration mode	av-symbol
📴	mobile phone off	av-symbol
♀️	female sign	gender
♂️	male sign	gender
⚧️	transgender symbol	gender
✖️	multiply	math
➕	plus	math
➖	minus	math
➗	divide	math
🟰	heavy equals sign	math
♾️	infinity	math
‼️	double exclamation mark	punctuation
⁉️	exclamation question mark	punctuation
❓	red question mark	punctuation
❔	white question mark	punctuation
❕	white exclamation mark	punctuation
❗	red exclamation mark	punctuation
〰️	wavy dash	punctuation
💱	currency exchange	currency
💲	heavy dollar sign	currency
⚕️	medical symbol	other-symbol
♻️	recycling symbol	other-symbol
⚜️	fleur-de-lis	other-symbol
🔱	trident emblem	other-symbol
📛	name badge	other-symbol
🔰	Japanese symbol for beginner	other-symbol
⭕	hollow red circle	other-symbol
✅	check mark button	other-symbol
☑️	check box with check	other-symbol
✔️	check mark	other-symbol
❌	cross mark	other-symbol
❎	cross mark button	other-symbol
➰	curly loop	other-symbol
➿	double curly loop	other-symbol
〽️	part alternation mark	other-symbol
✳️	eight-spoked asterisk	other-symbol
✴️	eight-pointed star	other-symbol
❇️	sparkle	other-symbol
©️	copyright	other-symbol
®️	registered	other-symbol
™️	trade mark	other-symbol
#️⃣	keycap: #	keycap
*️⃣	keycap: *	keycap
0️⃣	keycap: 0	keycap
1️⃣	keycap: 1	keycap
2️⃣	keycap: 2	keycap
3️⃣	keycap: 3	keycap
4️⃣	keycap: 4	keycap
5️⃣	keycap: 5	keycap
6️⃣	keycap: 6	keycap
7️⃣	keycap: 7	keycap
8️⃣	keycap: 8	keycap
9️⃣	keycap: 9	keycap
🔟	keycap: 10	keycap
🔠	input latin uppercase	alphanum
🔡	input latin lowercase	alphanum
🔢	input numbers	alphanum
🔣	input symbols	alphanum
🔤	input latin letters	alphanum
🅰️	A button (blood type)	alphanum
🆎	AB button (blood type)	alphanum
🅱️	B button (blood type)	alphanum
🆑	CL button	alphanum
🆒	COOL button	alphanum
🆓	FREE button	alphanum
ℹ️	information	alphanum
🆔	ID button	alphanum
Ⓜ️	circled M	alphanum
🆕	NEW button	alphanum
🆖	NG button	alphanum
🅾️	O button (blood type)	alphanum
🆗	OK button	alphanum
🅿️	P button	alphanum
🆘	SOS button	alphanum
🆙	UP! button	alphanum
🆚	VS button	alphanum
🈁	Japanese “here” button	alphanum
🈂️	Japanese “service charge” button	alphanum
🈷️	Japanese “monthly amount” button	alphanum
🈶	Japanese “not free of charge” button	alphanum
🈯	Japanese “reserved” button	alphanum
🉐	Japanese “bargain” button	alphanum
🈹	Japanese “discount” button	alphanum
🈚	Japanese “free of charge” button	alphanum
🈲	Japanese “prohibited” button	alphanum
🉑	Japanese “acceptable” button	alphanum
🈸	Japanese “application” button	alphanum
🈴	Japanese “passing grade” button	alphanum
🈳	Japanese “vacancy” button	alphanum
㊗️	Japanese “congratulations” button	alphanum
㊙️	Japanese “secret” button	alphanum
🈺	Japanese “open for business” button	alphanum
🈵	Japanese “no vacancy” button	alphanum
🔴	red circle	geometric
🟠	orange circle	geometric
🟡	yellow circle	geometric
🟢	green circle	geometric
🔵	blue circle	geometric
🟣	purple circle	geometric
🟤	brown circle	geometric
⚫	black circle	geometric
⚪	white circle	geometric
🟥	red square	geometric
🟧	orange square	geometric
🟨	yellow square	geometric
🟩	green square	geometric
🟦	blue square	geometric
🟪	purple square	geometric
🟫	brown square	geometric
⬛	black large square	geometric
⬜	white large square	geometric
◼️	black medium square	geometric
◻️	white medium square	geometric
◾	black medium-small square	geometric
◽	white medium-small square	geometric
▪️	black small square	geometric
▫️	white small square	geometric
🔶	large orange diamond	geometric
🔷	large blue diamond	geometric
🔸	small orange diamond	geometric
🔹	small blue diamond	geometric
🔺	red triangle pointed up	geometric
🔻	red triangle pointed down	geometric
💠	diamond with a dot	geometric
🔘	radio button	geometric
🔳	white square button	geometric
🔲	black square button	geometric
🏁	chequered flag	flag
🚩	triangular flag	flag
🎌	crossed flags	flag
🏴	black flag	flag
🏳️	white flag	flag
🏳️‍🌈	rainbow flag	flag
🏳️‍⚧️	transgender flag	flag
🏴‍☠️	pirate flag	flag
🇦🇨	flag: Ascension Island	country-flag
🇦🇩	flag: Andorra	country-flag
🇦🇪	flag: United Arab Emirates	country-flag
🇦🇫	flag: Afghanistan	country-flag
🇦🇬	flag: Antigua & Barbuda	country-flag
🇦🇮	flag: Anguilla	country-flag
🇦🇱	flag: Albania	country-flag
🇦🇲	flag: Armenia	country-flag
🇦🇴	flag: Angola	country-flag
🇦🇶	flag: Antarctica	country-flag
🇦🇷	flag: Argentina	country-flag
🇦🇸	flag: American Samoa	country-flag
🇦🇹	flag: Austria	country-flag
🇦🇺	flag: Australia	country-flag
🇦🇼	flag: Aruba	country-flag
🇦🇽	flag: Åland Islands	country-flag
🇦🇿	flag: Azerbaijan	country-flag
🇧🇦	flag: Bosnia & Herzegovina	country-flag
🇧🇧	flag: Barbados	country-flag
🇧🇩	flag: Bangladesh	country-flag
🇧🇪	flag: Belgium	country-flag
🇧🇫	flag: Burkina Faso	country-flag
🇧🇬	flag: Bulgaria	country-flag
🇧🇭	flag: Bahrain	country-flag
🇧🇮	flag: Burundi	country-flag
🇧🇯	flag: Benin	country-flag
🇧🇱	flag: St. Barthélemy	country-flag
🇧🇲	flag: Bermuda	country-flag
🇧🇳	flag: Brunei	country-flag
🇧🇴	flag: Bolivia	country-flag
🇧🇶	flag: Caribbean Netherlands	country-flag
🇧🇷	flag: Brazil	country-flag
🇧🇸	flag: Bahamas	country-flag
🇧🇹	flag: Bhutan	country-flag
🇧🇻	flag: Bouvet Island	country-flag
🇧🇼	flag: Botswana	country-flag
🇧🇾	flag: Belarus	country-flag
🇧🇿	flag: Belize	country-flag
🇨🇦	flag: Canada	country-flag
🇨🇨	flag: Cocos (Keeling) Islands	country-flag
🇨🇩	flag: Congo - Kinshasa	country-flag
🇨🇫	flag: Central African Republic	country-flag
🇨🇬	flag: Congo - Brazzaville	country-flag
🇨🇭	flag: Switzerland	country-flag
🇨🇮	flag: Côte d’Ivoire	country-flag
🇨🇰	flag: Cook Islands	country-flag
🇨🇱	flag: Chile	country-flag
🇨🇲	flag: Cameroon	country-flag
🇨🇳	flag: China	country-flag
🇨🇴	flag: Colombia	country-flag
🇨🇵	flag: Clipperton Island	country-flag
🇨🇷	flag: Costa Rica	country-flag
🇨🇺	flag: Cuba	country-flag
🇨🇻	flag: Cape Verde	country-flag
🇨🇼	flag: Curaçao	country-flag
🇨🇽	flag: Christmas Island	country-flag
🇨🇾	flag: Cyprus	country-flag
🇨🇿	flag: Czechia	country-flag
🇩🇪	flag: Germany	country-flag
🇩🇬	flag: Diego Garcia	country-flag
🇩🇯	flag: Djibouti	country-flag
🇩🇰	flag: Denmark	country-flag
🇩🇲	flag: Dominica	country-flag
🇩🇴	flag: Dominican Republic	country-flag
🇩🇿	flag: Algeria	country-flag
🇪🇦	flag: Ceuta & Melilla	country-flag
🇪🇨	flag: Ecuador	country-flag
🇪🇪	flag: Estonia	country-flag
🇪🇬	flag: Egypt	country-flag
🇪🇭	flag: Western Sahara	country-flag
🇪🇷	flag: Eritrea	country-flag
🇪🇸	flag: Spain	country-flag
🇪🇹	flag: Ethiopia	country-flag
🇪🇺	flag: European Union	country-flag
🇫🇮	flag: Finland	country-flag
🇫🇯	flag: Fiji	country-flag
🇫🇰	flag: Falkland Islands	country-flag
🇫🇲	flag: Micronesia	country-flag
🇫🇴	flag: Faroe Islands	country-flag
🇫🇷	flag: France	country-flag
🇬🇦	flag: Gabon	country-flag
🇬🇧	flag: United Kingdom	country-flag
🇬🇩	flag: Grenada	country-flag
🇬🇪	flag: Georgia	country-flag
🇬🇫	flag: French Guiana	country-flag
🇬🇬	flag: Guernsey	country-flag
🇬🇭	flag: Ghana	country-flag
🇬🇮	flag: Gibraltar	country-flag
🇬🇱	flag: Greenland	country-flag
🇬🇲	flag: Gambia	country-flag
🇬🇳	flag: Guinea	country-flag
🇬🇵	flag: Guadeloupe	country-flag
🇬🇶	flag: Equatorial Guinea	country-flag
🇬🇷	flag: Greece	country-flag
🇬🇸	flag: South Georgia & South Sandwich Islands	country-flag
🇬🇹	flag: Guatemala	country-flag
🇬🇺	flag: Guam	country-flag
🇬🇼	flag: Guinea-Bissau	country-flag
🇬🇾	flag: Guyana	country-flag
🇭🇰	flag: Hong Kong SAR China	country-flag
🇭🇲	flag: Heard Island & McDonald Islands	country-flag
🇭🇳	flag: Honduras	country-flag
🇭🇷	flag: Croatia	country-flag
🇭🇹	flag: Haiti	country-flag
🇭🇺	flag: Hungary	country-flag
🇮🇨	flag: Canary Islands	country-flag
🇮🇩	flag: Indonesia	country-flag
🇮🇪	flag: Ireland	country-flag
🇮🇱	flag: Israel	country-flag
🇮🇲	flag: Isle of Man	country-flag
🇮🇳	flag: India	country-flag
🇮🇴	flag: British Indian Ocean Territory	country-flag
🇮🇶	flag: Iraq	country-flag
🇮🇷	flag: Iran	country-flag
🇮🇸	flag: Iceland	country-flag
🇮🇹	flag: Italy	country-flag
🇯🇪	flag: Jersey	country-flag
🇯🇲	flag: Jamaica	country-flag
🇯🇴	flag: Jordan	country-flag
🇯🇵	flag: Japan	country-flag
🇰🇪	flag: Kenya	country-flag
🇰🇬	flag: Kyrgyzstan	country-flag
🇰🇭	flag: Cambodia	country-flag
🇰🇮	flag: Kiribati	country-flag
🇰🇲	flag: Comoros	country-flag
🇰🇳	flag: St. Kitts & Nevis	country-flag
🇰🇵	flag: North Korea	country-flag
🇰🇷	flag: South Korea	country-flag
🇰🇼	flag: Kuwait	country-flag
🇰🇾	flag: Cayman Islands	country-flag
🇰🇿	flag: Kazakhstan	country-flag
🇱🇦	flag: Laos	country-flag
🇱🇧	flag: Lebanon	country-flag
🇱🇨	flag: St. Lucia	country-flag
🇱🇮	flag: Liechtenstein	country-flag
🇱🇰	flag: Sri Lanka	country-flag
🇱🇷	flag: Liberia	country-flag
🇱🇸	flag: Lesotho	country-flag
🇱🇹	flag: Lithuania	country-flag
🇱🇺	flag: Luxembourg	country-flag
🇱🇻	flag: Latvia	country-flag
🇱🇾	flag: Libya	country-flag
🇲🇦	flag: Morocco	country-flag
🇲🇨	flag: Monaco	country-flag
🇲🇩	flag: Moldova	country-flag
🇲🇪	flag: Montenegro	country-flag
🇲🇫	flag: St. Martin	country-flag
🇲🇬	flag: Madagascar	country-flag
🇲🇭	flag: Marshall Islands	country-flag
🇲🇰	flag: North Macedonia	country-flag
🇲🇱	flag: Mali	country-flag
🇲🇲	flag: Myanmar (Burma)	country-flag
🇲🇳	flag: Mongolia	country-flag
🇲🇴	flag: Macao SAR China	country-flag
🇲🇵	flag: Northern Mariana Islands	country-flag
🇲🇶	flag: Martinique	country-flag
🇲🇷	flag: Mauritania	country-flag
🇲🇸	flag: Montserrat	country-flag
🇲🇹	flag: Malta	country-flag
🇲🇺	flag: Mauritius	country-flag
🇲🇻	flag: Maldives	country-flag
🇲🇼	flag: Malawi	country-flag
🇲🇽	flag: Mexico	country-flag
🇲🇾	flag: Malaysia	country-flag
🇲🇿	flag: Mozambique	country-flag
🇳🇦	flag: Namibia	country-flag
🇳🇨	flag: New Caledonia	country-flag
🇳🇪	flag: Niger	country-flag
🇳🇫	flag: Norfolk Island	country-flag
🇳🇬	flag: Nigeria	country-flag
🇳🇮	flag: Nicaragua	country-flag
🇳🇱	flag: Netherlands	country-flag
🇳🇴	flag: Norway	country-flag
🇳🇵	flag: Nepal	country-flag
🇳🇷	flag: Nauru	country-flag
🇳🇺	flag: Niue	country-flag
🇳🇿	flag: New Zealand	country-flag
🇴🇲	flag: Oman	country-flag
🇵🇦	flag: Panama	country-flag
🇵🇪	flag: Peru	country-flag
🇵🇫	flag: French Polynesia	country-flag
🇵🇬	flag: Papua New Guinea	country-flag
🇵🇭	flag: Philippines	country-flag
🇵🇰	flag: Pakistan	country-flag
🇵🇱	flag: Poland	country-flag
🇵🇲	flag: St. Pierre & Miquelon	country-flag
🇵🇳	flag: Pitcairn Islands	country-flag
🇵🇷	flag: Puerto Rico	country-flag
🇵🇸	flag: Palestinian Territories	country-flag
🇵🇹	flag: Portugal	country-flag
🇵🇼	flag: Palau	country-flag
🇵🇾	flag: Paraguay	country-flag
🇶🇦	flag: Qatar	country-flag
🇷🇪	flag: Réunion	country-flag
🇷🇴	flag: Romania	country-flag
🇷🇸	flag: Serbia	country-flag
🇷🇺	flag: Russia	country-flag
🇷🇼	flag: Rwanda	country-flag
🇸🇦	flag: Saudi Arabia	country-flag
🇸🇧	flag: Solomon Islands	country-flag
🇸🇨	flag: Seychelles	country-flag
🇸🇩	flag: Sudan	country-flag
🇸🇪	flag: Sweden	country-flag
🇸🇬	flag: Singapore	country-flag
🇸🇭	flag: St. Helena, Ascension & Tristan da Cunha	country-flag
🇸🇮	flag: Slovenia	country-flag
🇸🇯	flag: Svalbard & Jan Mayen	country-flag
🇸🇰	flag: Slovakia	country-flag
🇸🇱	flag: Sierra Leone	country-flag
🇸🇲	flag: San Marino	country-flag
🇸🇳	flag: Senegal	country-flag
🇸🇴	flag: Somalia	country-flag
🇸🇷	flag: Suriname	country-flag
🇸🇸	flag: South Sudan	country-flag
🇸🇹	flag: São Tomé & Príncipe	country-flag
🇸🇻	flag: El Salvador	country-flag
🇸🇽	flag: Sint Maarten	country-flag
🇸🇾	flag: Syria	country-flag
🇸🇿	flag: Eswatini	country-flag
🇹🇦	flag: Tristan da Cunha	country-flag
🇹🇨	flag: Turks & Caicos Islands	country-flag
🇹🇩	flag: Chad	country-flag
🇹🇫	flag: French Southern and Antarctic Lands	country-flag
🇹🇬	flag: Togo	country-flag
🇹🇭	flag: Thailand	country-flag
🇹🇯	flag: Tajikistan	country-flag
🇹🇰	flag: Tokelau	country-flag
🇹🇱	flag: Timor-Leste	country-flag
🇹🇲	flag: Turkmenistan	country-flag
🇹🇳	flag: Tunisia	country-flag
🇹🇴	flag: Tonga	country-flag
🇹🇷	flag: Türkiye	country-flag
🇹🇹	flag: Trinidad & Tobago	country-flag
🇹🇻	flag: Tuvalu	country-flag
🇹🇼	flag: Taiwan	country-flag
🇹🇿	flag: Tanzania	country-flag
🇺🇦	flag: Ukraine	country-flag
🇺🇬	flag: Uganda	country-flag
🇺🇲	flag: U.S. Outlying Islands	country-flag
🇺🇳	flag: United Nations	country-flag
🇺🇸	flag: United States	country-flag
🇺🇾	flag: Uruguay	country-flag
🇺🇿	flag: Uzbekistan	country-flag
🇻🇦	flag: Vatican City	country-flag
🇻🇨	flag: St. Vincent & Grenadines	country-flag
🇻🇪	flag: Venezuela	country-flag
🇻🇬	flag: British Virgin Islands	country-flag
🇻🇮	flag: U.S. Virgin Islands	country-flag
🇻🇳	flag: Vietnam	country-flag
🇻🇺	flag: Vanuatu	country-flag
🇼🇫	flag: Wallis & Futuna	country-flag
🇼🇸	flag: Samoa	country-flag
🇽🇰	flag: Kosovo	country-flag
🇾🇪	flag: Yemen	country-flag
🇾🇹	flag: Mayotte	country-flag
🇿🇦	flag: South Africa	country-flag
🇿🇲	flag: Zambia	country-flag
🇿🇼	flag: Zimbabwe	country-flag
🏴󠁧󠁢󠁥󠁮󠁧󠁿	flag: England	subdivision-flag
🏴󠁧󠁢󠁳󠁣󠁴󠁿	flag: Scotland	subdivision-flag
🏴󠁧󠁢󠁷󠁬󠁳󠁿	flag: Wales	subdivision-flag
"""#

    static let volumeManifest = #"""
name = "Volume"
description = "Volume Up, Down and Mute as rows; `vol 40` sets the output volume. ↵ again repeats."

[source]
run = "./items.sh"
refresh_minutes = 1440

[answer]                  # `vol 40`, `vol mute`
run    = "./find.sh"
prefix = "vol"
"""#

    static let volumeItems = #"""
#!/bin/sh
echo '{"title":"Volume Up","run":"./set.sh up","icon":"speaker.wave.3.fill","id":"volume:up"}'
echo '{"title":"Volume Down","run":"./set.sh down","icon":"speaker.wave.1.fill","id":"volume:down"}'
echo '{"title":"Mute","run":"./set.sh mute","icon":"speaker.slash.fill","id":"volume:mute"}'
echo '{"title":"Unmute","run":"./set.sh unmute","icon":"speaker.wave.2.fill","id":"volume:unmute"}'
# A typed argument: ↵ asks for the level, then runs `./set.sh <value>`.
echo '{"title":"Set Volume","run":"./set.sh","icon":"speaker.wave.2","id":"volume:set","arguments":[{"type":"dropdown","placeholder":"Level","data":[{"title":"0%","value":"0"},{"title":"25%","value":"25"},{"title":"50%","value":"50"},{"title":"75%","value":"75"},{"title":"100%","value":"100"}]}]}'
"""#

    static let volumeFind = #"""
#!/bin/sh
# `vol 40` → a row that sets 40%; `vol mute`, `vol up`… → that row. Nothing changes until ↵.
case $1 in
  up|down|mute|unmute) echo "{\"title\":\"Volume: $1\",\"run\":\"./set.sh $1\",\"icon\":\"speaker.wave.2.fill\",\"id\":\"volume:$1\"}" ;;
  *[!0-9]*|'') exit 0 ;;
  *) [ "$1" -le 100 ] && echo "{\"title\":\"Set volume to $1%\",\"run\":\"./set.sh $1\",\"icon\":\"speaker.wave.2.fill\",\"id\":\"volume:set\"}" ;;
esac
exit 0
"""#

    static let volumeSet = #"""
#!/bin/sh
# Changes the output volume with AppleScript, then says the new level in the footer.
case $1 in
  up)     osascript -e 'set volume output volume ((output volume of (get volume settings)) + 10)' -e 'set volume without output muted' ;;
  down)   osascript -e 'set volume output volume ((output volume of (get volume settings)) - 10)' ;;
  mute)   osascript -e 'set volume with output muted' ;;
  unmute) osascript -e 'set volume without output muted' ;;
  *[!0-9]*|'') echo "usage: set.sh up|down|mute|unmute|0-100" >&2; exit 64 ;;
  *)      osascript -e "set volume output volume $1" -e 'set volume without output muted' ;;
esac || exit 1
level=$(osascript -e 'output volume of (get volume settings)')
muted=$(osascript -e 'output muted of (get volume settings)')
case $level in
  *missing*) echo '{"notice":"This output has no volume control"}' ;;
  *) if [ "$muted" = true ]; then echo '{"notice":"🔇 Muted"}'; else echo "{\"notice\":\"🔊 Volume $level%\"}"; fi ;;
esac
"""#

    // MARK: - kill-process

    static let killManifest = #"""
name = "Kill Process"
description = "Your running processes, busiest first, live. ↵ quits one, ↵ again force-quits it. `kill <name>` finds one."

[source]
run = "./items.sh"
refresh_minutes = 1440

[answer]                  # `kill chrome`
run    = './list.sh rows "$1"'
prefix = "kill"
"""#

    static let killItems = #"""
#!/bin/sh
echo '{"title":"Kill Process","subtitle":"Running processes, busiest first","run":"./list.sh","icon":"xmark.octagon","id":"kill-process:list"}'
"""#

    static let killList = #"""
#!/bin/sh
# ./list.sh            a live list of your processes, busiest first (it reloads every 3 s and after a kill)
# ./list.sh rows <q>   just the rows whose name has <q>, for `kill <q>`
# Each row's ↵ runs ./kill.sh <pid>. Apps show their own icon.
set -eu
mode=${1:-view} query=${2:-}
if [ "$mode" = view ]; then
  echo '{"view":"list","title":"Processes","placeholder":"Filter processes…","reload":"./list.sh","refresh_seconds":3}'
fi
ps -U "$(id -u)" -o pid=,pcpu=,rss=,comm= | sort -k2,2nr | awk -v me="$$" -v mode="$mode" -v q="$query" '
function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); gsub(/\t/, " ", s); return s }
function size(kb) { return kb >= 1048576 ? sprintf("%.1f GB", kb / 1048576) : sprintf("%d MB", kb / 1024) }
{
  pid = $1; cpu = $2; kb = $3
  path = $0; sub(/^[ \t]*[0-9]+[ \t]+[0-9.,]+[ \t]+[0-9]+[ \t]+/, "", path)
  if (pid == me || path == "") next
  icon = "gearshape"; name = path
  if (match(path, /.*\.app\/Contents\/MacOS\//)) {          # an app: name it and show its icon
    app = substr(path, 1, RLENGTH - 16); icon = app
    name = app; sub(/.*\//, "", name); sub(/\.app$/, "", name)
  } else {
    sub(/.*\//, "", name)
  }
  if (name ~ /^(ps|sort|awk|list\.sh|loginwindow|euclid-bar|Euclid)$/) next   # this script, and what logs you out
  if (q != "" && index(tolower(name), tolower(q)) == 0) next
  gsub(/,/, ".", cpu)
  printf "{\"title\":\"%s\",\"subtitle\":\"%.1f%% CPU · %s · PID %d\",\"icon\":\"%s\",\"run\":\"./kill.sh %d\",\"id\":\"pid:%d\"}\n",
    esc(name), cpu, size(kb), pid, esc(icon), pid, pid
  if (++n == (mode == "view" ? 300 : 8)) exit
}'
"""#

    static let killKill = #"""
#!/bin/sh
# ./kill.sh <pid>: asks the process to quit (TERM). ↵ again within a minute force-quits it (KILL).
set -eu
pid=${1:-}
case $pid in ''|*[!0-9]*) echo "usage: kill.sh <pid>" >&2; exit 64 ;; esac
alive() { case $(ps -p "$pid" -o stat= 2>/dev/null) in ''|Z*) return 1 ;; esac; }  # a zombie has quit too
alive || { echo '{"notice":"It already quit"}'; exit 0; }
name=$(ps -p "$pid" -o comm=)
name=$(printf '%s' "${name##*/}" | sed 's/\\/\\\\/g; s/"/\\"/g')
mark="${TMPDIR:-/tmp}/euclid-kill-$pid"
if [ -f "$mark" ] && [ $(( $(date +%s) - $(cat "$mark") )) -lt 60 ]; then
  kill -KILL "$pid"
  rm -f "$mark"
  echo "{\"notice\":\"Force-quit $name\"}"
  exit 0
fi
kill -TERM "$pid"
sleep 0.5
if alive; then
  date +%s > "$mark"
  echo "{\"notice\":\"Asked $name to quit · ↵ again force-quits it\"}"
else
  echo "{\"notice\":\"Quit $name\"}"
fi
"""#

    // MARK: - docker

    static let dockerManifest = #"""
name = "Docker"
description = "Your containers, live: logs, a shell, open its port, start, stop and restart. Needs the docker CLI (Docker Desktop, OrbStack or colima)."

[source]
run = "./items.sh"
refresh_minutes = 1440

[settings]
terminal = ""   # how Open Shell opens a terminal: empty = Ghostty if you have it, else Terminal;
                # or a command that runs its arguments, e.g. "ghostty-run window"
"""#

    static let dockerItems = #"""
#!/bin/sh
echo '{"title":"Docker Containers","subtitle":"Running and stopped containers","run":"./containers.sh","icon":"shippingbox","id":"docker:containers"}'
"""#

    static let dockerContainers = #"""
#!/bin/sh
# Every container, running ones first, as a live list (reloads every 3 s). ↵ opens its page;
# ⌘K has the same actions right on the list.
set -eu
command -v docker >/dev/null 2>&1 || { echo "needs the docker CLI: install Docker Desktop, OrbStack or colima" >&2; exit 1; }
if ! out=$(docker ps -a --format '{{.State}}	{{.ID}}	{{json .Names}}	{{json .Image}}	{{json .Status}}' 2>&1); then
  echo "Docker isn't running: $(printf '%s\n' "$out" | head -n 1)" >&2; exit 1
fi
echo '{"view":"list","title":"Containers","placeholder":"Filter containers…","reload":"./containers.sh","refresh_seconds":3}'
[ -n "$out" ] || exit 0
printf '%s\n' "$out" | awk -F '\t' '
function inner(j) { return substr(j, 2, length(j) - 2) }   # a JSON string without its quotes
{
  icon = $1 == "running" ? "🟢" : $1 == "paused" || $1 == "restarting" ? "🟡" : "⚪️"
  id = $2
  if ($1 == "running")
    acts = "{\"title\":\"Logs\",\"run\":\"./logs.sh " id "\",\"icon\":\"doc.text\"},{\"title\":\"Open Shell\",\"run\":\"./shell.sh " id "\",\"icon\":\"terminal\"},{\"title\":\"Restart\",\"run\":\"./act.sh restart " id "\",\"icon\":\"arrow.clockwise\"},{\"title\":\"Stop\",\"run\":\"./act.sh stop " id "\",\"icon\":\"stop.fill\"}"
  else
    acts = "{\"title\":\"Start\",\"run\":\"./act.sh start " id "\",\"icon\":\"play.fill\"},{\"title\":\"Logs\",\"run\":\"./logs.sh " id "\",\"icon\":\"doc.text\"}"
  acts = acts ",{\"title\":\"Copy ID\",\"copy\":\"" id "\",\"icon\":\"doc.on.doc\"}"
  row = sprintf("{\"title\":%s,\"subtitle\":\"%s · %s\",\"icon\":\"%s\",\"run\":\"./container.sh %s\",\"id\":\"docker:%s\",\"actions\":[%s]}",
                $3, inner($4), inner($5), icon, id, id, acts)
  if ($1 == "running") print row; else rest = rest row "\n"
}
END { printf "%s", rest }'
"""#

    static let dockerContainer = #"""
#!/bin/sh
# ./container.sh <id>: what you can do with one container, live (reloads every 3 s).
set -eu
id=${1:-}
case $id in ''|*[!0-9a-f]*) echo "usage: container.sh <container id>" >&2; exit 64 ;; esac
info=$(docker inspect --format '{{.State.Status}}	{{json .Name}}' "$id" 2>&1) || { echo "no container $id: $info" >&2; exit 1; }
state=${info%%	*} name=${info#*	}
name=$(printf '%s' "$name" | sed 's/^"\//"/')
echo "{\"view\":\"list\",\"title\":$name,\"placeholder\":\"$state · Filter actions…\",\"reload\":\"./container.sh $id\",\"refresh_seconds\":3}"
row() { echo "{\"title\":\"$1\",\"icon\":\"$2\",\"run\":\"$3\",\"id\":\"docker:$id:$1\"}"; }
if [ "$state" = running ]; then
  row "Logs" "doc.text" "./logs.sh $id"
  row "Open Shell" "terminal" "./shell.sh $id"
  docker port "$id" 2>/dev/null | sed -n 's/.*:\([0-9][0-9]*\)$/\1/p' | sort -un | head -n 3 | while read -r port; do
    echo "{\"title\":\"Open localhost:$port\",\"icon\":\"safari\",\"open\":\"http://localhost:$port\",\"id\":\"docker:$id:port:$port\"}"
  done
  row "Restart" "arrow.clockwise" "./act.sh restart $id"
  row "Stop" "stop.fill" "./act.sh stop $id"
else
  row "Start" "play.fill" "./act.sh start $id"
  row "Logs" "doc.text" "./logs.sh $id"
fi
echo "{\"title\":\"Copy ID\",\"icon\":\"doc.on.doc\",\"copy\":\"$id\",\"id\":\"docker:$id:copy\"}"
"""#

    static let dockerLogs = #"""
#!/bin/sh
# ./logs.sh <id>: its last 200 log lines, newest first, live (reloads every 2 s).
set -eu
id=${1:-}
case $id in ''|*[!0-9a-f]*) echo "usage: logs.sh <container id>" >&2; exit 64 ;; esac
echo "{\"view\":\"detail\",\"title\":\"Logs · newest first\",\"code\":true,\"reload\":\"./logs.sh $id\",\"refresh_seconds\":2}"
docker logs --tail 200 "$id" 2>&1 | { tail -r 2>/dev/null || tac; }
"""#

    static let dockerAct = #"""
#!/bin/sh
# ./act.sh start|stop|restart <id>. Start waits, so you see why it failed; stop and restart can
# take a while (the container gets time to shut down), so they go on in the background.
set -eu
verb=${1:-} id=${2:-}
case $id in ''|*[!0-9a-f]*) echo "usage: act.sh start|stop|restart <container id>" >&2; exit 64 ;; esac
case $verb in
  start)   docker start "$id" >/dev/null; echo '{"notice":"Started"}' ;;
  stop)    nohup docker stop "$id" >/dev/null 2>&1 & echo '{"notice":"Stopping…"}' ;;
  restart) nohup docker restart "$id" >/dev/null 2>&1 & echo '{"notice":"Restarting…"}' ;;
  *) echo "usage: act.sh start|stop|restart <container id>" >&2; exit 64 ;;
esac
"""#

    static let dockerShell = #"""
#!/bin/sh
# ./shell.sh <id>: a terminal with a shell inside the container (bash if it has it).
set -eu
id=${1:-}
case $id in ''|*[!0-9a-f]*) echo "usage: shell.sh <container id>" >&2; exit 64 ;; esac
term=${EUCLID_SETTING_TERMINAL:-}
if [ -z "$term" ] && { [ -d /Applications/Ghostty.app ] || [ -d "$HOME/Applications/Ghostty.app" ]; }; then
  term="ghostty-run tab"
fi
if [ -n "$term" ]; then
  $term docker exec -it "$id" sh -c 'command -v bash >/dev/null && exec bash || exec sh'
else
  osascript -e "tell application \"Terminal\" to do script \"docker exec -it $id sh -c 'command -v bash >/dev/null && exec bash || exec sh'\"" \
            -e 'tell application "Terminal" to activate' >/dev/null
fi
"""#

    // MARK: - herdr

    // MARK: rex: coding agents in Rex (Superlogical), from the status they report (OSC 7501)

    static let rexManifest = #"""
name = "Rex"
description = "Your coding agents in Rex, live: the ones waiting on you first, with what they ask. ↵ jumps to the agent's block. Needs Rex (superlogical.com/rex) and jq."

[source]
run = "./items.sh"
refresh_minutes = 1

[badge]                    # e.g. "1 needs you · 2 working"; hidden while no agent reports a status
run   = "./badge.sh"
icon  = "person.2.wave.2"
refresh_minutes = 1
click = "./focus.sh next"  # jumps to the agent that needs you

[settings]
app = "Rex"  # brought to the front when you jump to an agent (empty = don't)
"""#

    /// Shared by the rex scripts. `agents` prints one agent per line, the ones that need you first:
    /// rank, state, session, block, name, kind, message, all tab-separated. Rex's agents report their own
    /// state (OSC 7501: idle, working, blocked with kind permission|question|auth, done, error); a block that
    /// reports nothing isn't an agent and isn't listed.
    static let rexLib = #"""
# Sourced by the rex scripts. Commands from Rex's CLI reference: `rex block ls -A --json` (every block in every
# session) and `rex block call -b <block> program_status` (its status records). Field names are read loosely,
# since Rex is new: blocks[] or a bare array; block_id or id; label or name; session_id or session.
command -v rex >/dev/null 2>&1 || { echo "needs rex: superlogical.com/rex" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "needs jq: brew install jq" >&2; exit 1; }
tab=$(printf '\t')

blocks() { # session, block, label: one block per line
  out=$(rex block ls -A --json 2>&1) || { echo "Rex isn't running: $(printf '%s\n' "$out" | head -n 1)" >&2; return 1; }
  printf '%s\n' "$out" | jq -r '(if type == "array" then . else (.blocks // []) end)[]
    | [(.session_id // .session // "" | tostring), (.block_id // .id // "" | tostring), (.label // .name // "" | tostring)] | @tsv'
}

agents() {
  list=$(blocks) || return 1
  printf '%s\n' "$list" | while IFS="$tab" read -r session block label; do
    # Ids go into commands and into the bar's run strings: plain ones only.
    case $block in ''|-*|*[!A-Za-z0-9:_.-]*) continue ;; esac
    case $session in -*|*[!A-Za-z0-9:_.-]*) continue ;; esac
    rex block call ${session:+-s "$session"} -b "$block" program_status 2>/dev/null | jq -r --arg s "$session" --arg b "$block" --arg l "$label" '
      (.records // []) | (map(select((.id // "") | tostring | contains("/") | not)) + .)[0] // empty
      | select(.state != null and .state != "clear")
      | [(({"blocked": 0, "error": 1, "done": 2, "working": 3, "idle": 4})[.state] // 5), .state, $s, $b,
         (if $l != "" then $l else (.effective_app // .app // "agent") end), (.kind // ""),
         ((.msg // "") | gsub("[\t\n\r]+"; " ") | .[0:100])]
      | map(tostring | if . == "" then "-" else . end) | @tsv' 2>/dev/null || true
  done | sort -t "$tab" -k1,1n
}

summary() {
  awk -F '\t' 'NF { n[$2]++ }
    END { s = ""; if (n["blocked"]) s = n["blocked"] (n["blocked"] == 1 ? " needs" : " need") " you"
          if (n["error"]) s = s (s ? " · " : "") n["error"] " failed"
          if (n["working"]) s = s (s ? " · " : "") n["working"] " working"
          if (n["done"]) s = s (s ? " · " : "") n["done"] " done"
          print s }'
}

row() { # rank state session block name kind message ("-" = none: `read` folds empty tab-separated fields)
  jq -cn --arg st "$2" --arg s0 "$3" --arg b "$4" --arg n "$5" --arg k0 "$6" --arg m0 "$7" '
    def none: if . == "-" then "" else . end;
    ($s0 | none) as $s | ($k0 | none) as $k | ($m0 | none) as $m |
    {title: $n,
     subtitle: ([({"blocked": "needs you", "error": "failed", "done": "done", "working": "working", "idle": "idle"})[$st] // $st,
                 (if $st == "blocked" and $k != "" then {"permission": "asks permission", "question": "has a question",
                   "auth": "needs a login"}[$k] // $k else "" end), $m] | map(select(. != "")) | join(" · ")),
     icon: ({"blocked": "🔴", "error": "❌", "done": "🟢", "working": "🟡", "idle": "⚪️"}[$st] // "❔"),
     run: ("./focus.sh " + $b + (if $s != "" then " " + $s else "" end)), id: ("rex:" + $b), label: "Rex",
     suggest: ($st == "blocked")}'
}
"""#

    static let rexItems = #"""
#!/bin/sh
# In search: one row per agent (typing its name finds it), the ones that need you first; on the empty bar,
# the ones waiting on you.
set -eu
. ./lib.sh
agents | while IFS="$tab" read -r rank st session block name kind msg; do
  [ -n "$block" ] && row "$rank" "$st" "$session" "$block" "$name" "$kind" "$msg"
done
exit 0
"""#

    static let rexBadge = #"""
#!/bin/sh
# The badge: "1 needs you · 2 working". Prints nothing (hidden) while Rex or its agents aren't running.
. ./lib.sh 2>/dev/null || exit 0
badge=$(agents 2>/dev/null | summary)
[ -z "$badge" ] || printf '%s\n' "$badge"
"""#

    static let rexFocus = #"""
#!/bin/sh
# ./focus.sh <block> [session]: show that agent's block in Rex. ./focus.sh next: the agent waiting on you
# longest (else a failed or done one).
set -eu
. ./lib.sh
block=${1:-}; session=${2:-}
if [ "$block" = next ]; then
  first=$(agents | awk -F '\t' '$2 == "blocked" || $2 == "error" || $2 == "done" { print $4 "\t" $3; exit }')
  [ -n "$first" ] || { echo "No agent needs you" >&2; exit 1; }
  block=${first%%"$tab"*}; session=${first#*"$tab"}
  [ "$session" != - ] || session=""
fi
case $block in ''|-*|*[!A-Za-z0-9:_.-]*) echo "usage: focus.sh <block id> [session]" >&2; exit 64 ;; esac
case $session in -*|*[!A-Za-z0-9:_.-]*) echo "usage: focus.sh <block id> [session]" >&2; exit 64 ;; esac
rex focus ${session:+-s "$session"} "$block"
app=${EUCLID_SETTING_APP-Rex}
[ -z "$app" ] || open -a "$app" 2>/dev/null || true
"""#

    static let herdrManifest = #"""
name = "Herdr"
description = "Your herdr coding agents, live: the ones waiting on you come first. ↵ answers one that needs you (its own choices, one key each) or jumps to its pane. Needs herdr (brew install herdr) and jq."

[source]
run = "./items.sh"
refresh_minutes = 1

[badge]                    # e.g. "1 needs you · 2 working"; hidden while no agent runs
run   = "./badge.sh"
icon  = "person.2.wave.2"
refresh_minutes = 1
click = "./answers.sh next"  # answers the agents that need you (or jumps to one that is done)

[settings]
app    = "Ghostty"  # the terminal running herdr, brought to the front on ↵ (empty = don't)
notify = "true"     # a notification when an agent starts waiting on you ("false" = badge only);
                    # with terminal-notifier installed, clicking it jumps to the agent
nudge  = ""         # minutes: one more notification when it is still waiting after that long (empty = never)
mute   = "30"       # minutes ⌘K Mute silences one agent for (or until it finishes)
quiet  = ""         # hours with no notifications, e.g. "22-8" (local time; the badge still counts)
sound  = ""         # a sound per agent, e.g. "claude=Glass, codex=Ping, *=Pop", or one for all: "Glass"
                    # (names from /System/Library/Sounds; empty = the system default)
"""#

    /// Shared by every herdr script: `agents` prints one agent per line, the ones that need you first:
    /// rank, status, target (pane id), name, where (cwd or terminal title), all tab-separated.
    static let herdrLib = #"""
# Sourced by the herdr scripts. Reads `herdr agent list` (JSON) through jq. Field names checked against
# herdr's API schema (src/api/schema, Nov 2026): result.agents[] with pane_id, agent_status, name, agent,
# display_agent, cwd, foreground_cwd and agent_session {agent, kind, value}.
command -v herdr >/dev/null 2>&1 || { echo "needs herdr: brew install herdr" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "needs jq: brew install jq" >&2; exit 1; }

agents() {
  out=$(herdr agent list 2>&1) || { echo "herdr isn't running: $(printf '%s\n' "$out" | head -n 1)" >&2; return 1; }
  printf '%s\n' "$out" | jq -r '
    def str: if type == "string" then . elif type == "object" then (.name // .label // .id // "") | tostring
             elif . == null then "" else tostring end;
    def rank: {"blocked": 0, "done": 1, "working": 2, "idle": 3}[.] // 4;
    [(.result.agents // .result.panes // .agents // .panes // (if type == "array" then . else [] end))[]
    | ((.agent_status // .status // .state) | str | ascii_downcase) as $st
    | ($st | if . == "" then "unknown" else . end) as $st
    | ((.pane_id // .pane.pane_id // .target // .id) | str) as $target
    | select($target != "")
    | [($st | rank), $st, $target, (.state_change_seq // 0),
       # the label herdr shows for the state when the agent reports one ("Waiting for approval"), else ours.
       ((.state_labels // {})[$st] // {"blocked": "needs you", "done": "done", "working": "working", "idle": "idle"}[$st]
        // "unknown" | str | if . == "" then "unknown" else . end),
       (((.name // .display_agent // .agent // .title) | str) | if . == "" then $target else . end) as $name
       # what it is working on (the summary or title an integration reports, else the title the agent gives its
       # terminal, which Claude Code keeps as the task) ahead of its folder; never just its name again
       | ([.tokens.summary?, .title, (.terminal_title_stripped // .terminal_title)] | map(str | gsub("^\\s+|\\s+$"; ""))
          | map(select(. != "" and . != $name)) | first // "") as $task
       | ((.foreground_cwd // .cwd) | str | sub("^" + env.HOME; "~")) as $dir
       | $name, ([$task, $dir] | map(select(. != "")) | join(" · "))]]
    | sort_by(.[0])[] | map(tostring | gsub("[\t\n]"; " ")) | @tsv' |
  # Within a status, the one in it longest first (when Euclid first saw it there; new ones last),
  # so the agent that has waited longest on you is on top and is where the badge click goes.
  awk -F '\t' -v OFS='\t' -v f="$(since_file)" '
    BEGIN { while ((getline l < f) > 0) { split(l, a, "\t"); at[a[1] "\t" a[2]] = a[3] } }
    { k = ($3 "\t" $4) in at ? at[$3 "\t" $4] : 9999999999; print k, $0 }' |
    sort -s -t "$(printf '\t')" -k2,2n -k1,1n | cut -f 2-
}

# Where waited() keeps when each agent entered its state: target, seq, epoch seconds.
since_file() { echo "${TMPDIR:-/tmp}/euclid-herdr-since-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)"; }

# "1 needs you · 2 working · 1 done" from agents' lines; empty when none is running.
summary() {
  awk -F '\t' 'NF { n[$2]++ }
    END { s = ""; if (n["blocked"]) s = n["blocked"] (n["blocked"] == 1 ? " needs" : " need") " you"
          if (n["working"]) s = s (s ? " · " : "") n["working"] " working"
          if (n["done"]) s = s (s ? " · " : "") n["done"] " done"
          print s }'
}

icon() {
  case $1 in blocked) echo "🔴" ;; done) echo "🟢" ;; working) echo "🟡" ;; idle) echo "⚪️" ;; *) echo "❔" ;; esac
}

# What a waiting agent asks: the last line on its screen with a "?" that isn't a menu choice
# ("Do you want to make this edit to app.ts?"), at most 100 characters; empty if none.
question() {
  herdr agent read "$1" --source visible --lines 30 2>/dev/null | question_in
}
question_in() { # the same, from a screen on stdin
    awk '{ sub(/^[ \t│|>❯›»*•]+/, ""); sub(/[ \t│|]+$/, "") } /\?/ && !/^[1-9][.)] / { q = $0 } END { print q }' |
    jq -Rr 'gsub("\\t"; " ") | if length > 100 then .[:99] + "…" else . end' 2>/dev/null || true
}

# question, read once per state: the answer is kept until herdr's state_change_seq for the agent moves on,
# so the live list (every 2 s) doesn't read every waiting agent's screen again. <pane id> <seq>
asked() {
  cache="${TMPDIR:-/tmp}/euclid-herdr-asked-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)"
  if [ "${2:-0}" != 0 ] && [ -f "$cache" ]; then
    hit=$(awk -F '\t' -v t="$1" -v s="$2" '$1 == t && $2 == s { print $3; f = 1; exit } END { exit !f }' "$cache") &&
      { printf '%s\n' "$hit"; return; }
  fi
  q=$(question "$1")
  if [ "${2:-0}" != 0 ]; then
    { [ -f "$cache" ] && awk -F '\t' -v t="$1" '$1 != t' "$cache"; printf '%s\t%s\t%s\n' "$1" "$2" "$q"; } > "$cache.$$" &&
      mv -f "$cache.$$" "$cache"
  fi
  printf '%s\n' "$q"
}

# Seconds it has been in its state, counted from when Euclid first listed it there (so up to a refresh
# late); nothing without herdr's state_change_seq. <pane id> <seq>
age() {
  [ "${2:-0}" != 0 ] || return 0
  since=$(since_file)
  now=$(date +%s)
  at=$( [ -f "$since" ] && awk -F '\t' -v t="$1" -v s="$2" '$1 == t && $2 == s { print $3; exit }' "$since") || at=""
  if [ -z "$at" ]; then
    at=$now
    { [ -f "$since" ] && awk -F '\t' -v t="$1" '$1 != t' "$since"; printf '%s\t%s\t%s\n' "$1" "$2" "$now"; } > "$since.$$" &&
      mv -f "$since.$$" "$since"
  fi
  echo $(( now - at ))
}

# How long it has been in its state, for people: "12 min", "2 h"; empty under a minute or without the seq.
waited() {
  age=$(age "$1" "$2")
  [ -n "$age" ] || return 0
  if [ "$age" -ge 86400 ]; then echo "$(( age / 86400 )) d"
  elif [ "$age" -ge 3600 ]; then echo "$(( age / 3600 )) h"
  elif [ "$age" -ge 60 ]; then echo "$(( age / 60 )) min"
  fi
}

# The choice you sent last time an agent asked this exact question ("2"), so Answer… can mark it.
answers_file() { echo "${TMPDIR:-/tmp}/euclid-herdr-answers-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)"; }
last_answer() { # <question>
  [ -n "$1" ] && [ -f "$(answers_file)" ] || return 0
  awk -F '\t' -v q="$1" '$1 == q { a = $2 } END { if (a != "") print a }' "$(answers_file)"
}
remember() { # <question> <answer>: only menu choices and y/n, the newest 200 questions
  [ -n "$1" ] || return 0
  case $2 in [1-9]|y|n) ;; *) return 0 ;; esac
  f=$(answers_file)
  { [ -f "$f" ] && awk -F '\t' -v q="$1" '$1 != q' "$f"; printf '%s\t%s\n' "$1" "$2"; } | tail -n 200 > "$f.$$" &&
    mv -f "$f.$$" "$f"
}

# A pane id goes into commands, so only plain ids are accepted (w1:p2, my-agent).
valid_target() {
  case $1 in ''|-*|*[!A-Za-z0-9:_.-]*) echo "not a herdr agent: $1" >&2; exit 64 ;; esac
}

# Muted agents get no banners until the time written next to them (epoch seconds), one line each;
# "*" mutes them all (Mute All for 1 Hour).
muted_file() { echo "${TMPDIR:-/tmp}/euclid-herdr-muted-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)"; }
quiet_now() { # true inside the quiet setting's hours ("22-8" wraps past midnight; "" = never)
  case ${EUCLID_SETTING_QUIET:-} in [0-9]-[0-9]|[0-9]-[0-9][0-9]|[0-9][0-9]-[0-9]|[0-9][0-9]-[0-9][0-9]) ;; *) return 1 ;; esac
  awk -v q="$EUCLID_SETTING_QUIET" -v h="$(date +%H)" 'BEGIN { split(q, a, "-"); f = a[1] + 0; t = a[2] + 0; h += 0
    if (f > 23 || t > 24 || f == t) exit 1
    exit !(f < t ? (h >= f && h < t) : (h >= f || h < t)) }'
}
muted_until() { # <pane id, or *>: when its mute ends, as HH:MM local time (nothing when it isn't muted)
  f=$(muted_file); [ -f "$f" ] || return 0
  at=$(awk -F '\t' -v t="$1" -v now="$(date +%s)" '$1 == t && $2 > now && $2 > m { m = $2 } END { if (m) print m }' "$f")
  [ -n "$at" ] || return 0
  date -r "$at" +%H:%M 2>/dev/null || date -d "@$at" +%H:%M 2>/dev/null || true # macOS, else GNU
}
mute_minutes() { # the mute setting, when it's a whole number of minutes; else 30
  case ${EUCLID_SETTING_MUTE:-} in ''|*[!0-9]*|0) echo 30 ;; *) echo "$EUCLID_SETTING_MUTE" ;; esac
}
muted() { # <pane id, or *>: true while that agent (or every agent) is muted
  f=$(muted_file); [ -f "$f" ] || return 1
  awk -F '\t' -v t="$1" -v now="$(date +%s)" '($1 == t || $1 == "*") && $2 > now { found = 1 } END { exit !found }' "$f"
}

# One agent as a JSON item, with ⌘K actions.
row() { # rank status target seq status-text name where
  # One that needs you shows what it asks instead of its folder: you see the question in the bar.
  q=""; [ "$2" != blocked ] || q=$(asked "$3" "$4")
  # Waiting on you, or done and unseen: say for how long, so the oldest gets answered first.
  a=""; case $2 in blocked|done) a=$(waited "$3" "$4") ;; esac
  # Muted: say until when ("muted until 14:30"), so you know when banners come back.
  m=""; u=""
  if muted "*"; then m="all muted"; u=$(muted_until "*"); elif muted "$3"; then m=muted; u=$(muted_until "$3"); fi
  m="$m${u:+ until $u}"
  jq -cn --arg st "$2" --arg t "$3" --arg s "$5${a:+ ($a)}${m:+ · $m}" --arg m "$m" --arg ml "$(mute_minutes)" --arg n "$6" --arg w "${7:-}" --arg q "$q" --arg i "$(icon "$2")" '
    {title: $n, subtitle: ([$s, (if $q != "" then $q else $w end)] | map(select(. != "")) | join(" · ")),
     icon: $i, run: (if $st == "blocked" then "./answers.sh " else "./focus.sh " end + $t), id: ("herdr:" + $t), label: "Herdr",
     suggest: ($st == "blocked"),   # agents waiting on you show on the empty bar
     actions: [{title: "Read Its Screen", run: ("./read.sh " + $t), icon: "text.viewfinder"},
               {title: "Answer…", run: ("./answers.sh " + $t), icon: "arrowshape.turn.up.left"},
               {title: "Jump to Pane", run: ("./focus.sh " + $t), icon: "arrow.up.right.square"},
               {title: "Why This Status?", run: ("./explain.sh " + $t), icon: "questionmark.circle"},
               (if ($m | startswith("all muted")) then {title: "Unmute All", run: "./mute.sh all off", icon: "bell"}
                elif $m != "" then {title: "Unmute", run: ("./mute.sh " + $t + " off"), icon: "bell"}
                else {title: ("Mute for " + $ml + " Min"), run: ("./mute.sh " + $t), icon: "bell.slash"} end),
               {title: "Copy Pane ID", copy: $t, icon: "doc.on.doc"}]}'
}
"""#

    static let herdrItems = #"""
#!/bin/sh
# In search: "Herdr Agents" (opens the live list) and one row per agent, so typing its name finds it.
set -eu
. ./lib.sh
list=$(agents)
summary=$(printf '%s\n' "$list" | summary)
echo "{\"title\":\"Herdr Agents\",\"subtitle\":\"${summary:-No agent needs you}\",\"run\":\"./agents.sh\",\"icon\":\"person.2.wave.2\",\"id\":\"herdr:agents\"}"
printf '%s\n' "$list" | while IFS="$(printf '\t')" read -r rank st target seq stext name where; do
  [ -n "$target" ] && row "$rank" "$st" "$target" "$seq" "$stext" "$name" "$where"
done
exit 0
"""#

    static let herdrAgents = #"""
#!/bin/sh
# Every agent, the ones that need you first, as a live list (reloads every 2 s).
set -eu
. ./lib.sh
list=$(agents)
echo '{"view":"list","title":"Herdr Agents","placeholder":"Filter agents…","reload":"./agents.sh","refresh_seconds":2}'
[ -n "$list" ] || { echo '{"title":"No agents running","subtitle":"Start one in herdr, e.g. claude or codex in a pane","icon":"person.2.wave.2","id":"herdr:none"}'; exit 0; }
waiting=$(printf '%s\n' "$list" | awk -F '\t' '$2 == "blocked"' | grep -c . || true)
if [ "$waiting" -gt 1 ]; then
  echo "{\"title\":\"Answer All $waiting\",\"subtitle\":\"Every agent that needs you, in one list\",\"icon\":\"checklist\",\"run\":\"./answers.sh all\",\"id\":\"herdr:answer-all\"}"
fi
printf '%s\n' "$list" | while IFS="$(printf '\t')" read -r rank st target seq stext name where; do
  [ -n "$target" ] && row "$rank" "$st" "$target" "$seq" "$stext" "$name" "$where"
done
# Last, after the agents. In a meeting: no banners from any agent for an hour; the badge keeps counting.
if muted "*"; then
  echo '{"title":"Unmute All","subtitle":"Agents are muted: no notifications","icon":"bell","run":"./mute.sh all off","id":"herdr:mute-all"}'
else
  echo '{"title":"Mute All for 1 Hour","subtitle":"No notifications from any agent; they stay listed","icon":"bell.slash","run":"./mute.sh all","id":"herdr:mute-all"}'
fi
exit 0
"""#

    static let herdrBadge = #"""
#!/bin/sh
# The badge: "1 needs you · 2 working". Prints nothing (hidden) while herdr or its agents aren't running.
# With notify = "true", also a macOS notification for each agent that started waiting on you since the
# last check (the first check after install only takes note, so you aren't flooded), and with nudge = "<min>",
# one more for an agent still waiting after that many minutes.
. ./lib.sh 2>/dev/null || exit 0
list=$(agents 2>/dev/null) || exit 0
# 🔕 in front while Mute All is on, so you know why no banner comes.
badge=$(printf '%s\n' "$list" | summary)
[ -z "$badge" ] || { ! { muted "*" || quiet_now; } || badge="🔕 $badge"; printf '%s\n' "$badge"; }
# Muting one agent lasts until it finishes its task: its next question is new work, so it gets a banner.
# (Mute All stays on for its hour.)
finished=$(printf '%s\n' "$list" | awk -F '\t' '$2 == "done" { print $3 }')
mf=$(muted_file)
if [ -n "$finished" ] && [ -f "$mf" ]; then
  printf '%s\n' "$finished" | awk -F '\t' 'NR == FNR { d[$1] = 1; next } !($1 in d)' - "$mf" > "$mf.$$" && mv -f "$mf.$$" "$mf"
fi
[ "${EUCLID_SETTING_NOTIFY:-true}" = true ] || exit 0
tab=$(printf '\t')
blocked=$(printf '%s\n' "$list" | awk -F '\t' '$2 == "blocked" { print $3 "\t" $4 "\t" $6 }')
key=$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)
seen="${TMPDIR:-/tmp}/euclid-herdr-notified-$key"
# Quiet hours: take note of who waits, so the morning doesn't start with a pile of banners (one summary instead).
quietmark="${TMPDIR:-/tmp}/euclid-herdr-quiet-$key"
if quiet_now; then printf '%s\n' "$blocked" | cut -f 1 > "$seen"; : > "$quietmark"; exit 0; fi
# terminal-notifier (brew install terminal-notifier) makes a click jump to the agent; else osascript.
notifier=$(command -v terminal-notifier 2>/dev/null || true)
herdr=$(command -v herdr)
app=${EUCLID_SETTING_APP-Ghostty}
# The sound setting for one agent: "claude=Glass, codex=Ping, *=Pop" (case doesn't matter), or a bare "Glass" for
# all. Prints nothing for the system default; a name with anything but letters, digits, space, - or _ is ignored.
sound_for() { # <agent name>
  printf '%s\n' "${EUCLID_SETTING_SOUND:-}" | awk -F ',' -v n="$1" '
    { for (i = 1; i <= NF; i++) {
        f = $i; gsub(/^[ \t]+|[ \t]+$/, "", f); if (f == "") continue
        p = index(f, "="); if (p == 0) { any = f; continue }
        k = substr(f, 1, p - 1); v = substr(f, p + 1); gsub(/[ \t]+$/, "", k); gsub(/^[ \t]+/, "", v)
        if (tolower(k) == tolower(n)) { hit = v; found = 1 } else if (k == "*") any = v } }
    END { print (found ? hit : any) }' | awk '/^[A-Za-z0-9 _-]+$/'
}
notify() { # <pane id> <message> [agent name]
  snd=$(sound_for "${3:-*}")
  if [ -n "$notifier" ]; then
    # A click jumps to the agent. The target is a plain id (checked by the caller); the app is quoted.
    jump="'$herdr' agent focus '$1'"
    case $app in *"'"*) ;; ?*) jump="$jump && open -a '$app'" ;; esac
    if [ -n "$snd" ]; then
      "$notifier" -title Herdr -message "$2" -group "herdr-$1" -execute "$jump" -sound "$snd" >/dev/null 2>&1 || true
    else
      "$notifier" -title Herdr -message "$2" -group "herdr-$1" -execute "$jump" >/dev/null 2>&1 || true
    fi
  else
    # The message and sound are arguments, never part of the script text.
    osascript - "Herdr" "$2" "$snd" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
  if item 3 of argv is "" then
    display notification (item 2 of argv) with title (item 1 of argv)
  else
    display notification (item 2 of argv) with title (item 1 of argv) sound name (item 3 of argv)
  end if
end run
APPLESCRIPT
  fi
}
# Kept outside the plugin folder, so writing them never looks like an edit to Euclid.
# Quiet hours just ended: one banner for everyone still waiting; a click jumps to the first.
if [ -f "$quietmark" ]; then
  rm -f "$quietmark"
  first=$(printf '%s\n' "$blocked" | awk -F '\t' 'NF && $1 ~ /^[A-Za-z0-9:_.][A-Za-z0-9:_.-]*$/ { print $1; exit }')
  n=$(printf '%s\n' "$blocked" | grep -c . || true)
  if [ -n "$first" ]; then
    if [ "$n" -eq 1 ]; then notify "$first" "1 agent waited on you during quiet hours"
    else notify "$first" "$n agents waited on you during quiet hours"; fi
  fi
fi
nudged="${TMPDIR:-/tmp}/euclid-herdr-nudged-$key"
nudge=${EUCLID_SETTING_NUDGE:-}
case $nudge in *[!0-9]*|0) nudge="" ;; esac
[ -f "$nudged" ] || : > "$nudged"
if [ -f "$seen" ]; then
  printf '%s\n' "$blocked" | while IFS="$tab" read -r target seq name; do
    case $target in ''|-*|*[!A-Za-z0-9:_.-]*) continue ;; esac
    age=$(age "$target" "$seq") # also starts its clock, so "(12 min)" is right without the list open
    ! muted "$target" || continue # muted from ⌘K: the badge still counts it, no banner
    if ! grep -qxF "$target" "$seen"; then
      # Its question in the banner, so you can tell an approval from a crash without switching.
      asks=$(question "$target")
      notify "$target" "$name needs you${asks:+: $asks}" "$name"
    elif [ -n "$nudge" ] && ! grep -qxF "$target$tab$seq" "$nudged"; then
      # Still waiting after `nudge` minutes in this same state: once more, then not again until it waits anew.
      [ -n "$age" ] && [ "$age" -ge $(( nudge * 60 )) ] || continue
      printf '%s\t%s\n' "$target" "$seq" >> "$nudged"
      asks=$(asked "$target" "$seq")
      notify "$target" "$name still needs you ($(waited "$target" "$seq"))${asks:+: $asks}" "$name"
    fi
  done
fi
printf '%s\n' "$blocked" | cut -f 1 > "$seen"
"""#

    static let herdrMute = #"""
#!/bin/sh
# ./mute.sh <pane id> [minutes]: no notifications for that agent for a while (default: the mute setting, 30); it stays in
# the list and the badge. ./mute.sh <pane id> off: banners again. ./mute.sh all [minutes]: every agent
# (default 60), e.g. for a meeting.
set -eu
. ./lib.sh
target=${1:-}; minutes=${2:-$(mute_minutes)}
if [ "$target" = all ]; then target="*"; minutes=${2:-60}; else valid_target "$target"; fi
f=$(muted_file)
keep() { [ -f "$f" ] && awk -F '\t' -v t="$target" -v now="$(date +%s)" '$1 != t && $2 > now' "$f" || true; }
if [ "$minutes" = off ]; then
  keep > "$f.$$" && mv -f "$f.$$" "$f"
  [ "$target" = "*" ] && echo '{"notice":"Notifications back on"}' || echo '{"notice":"Notifications back on for this agent"}'
  exit 0
fi
case $minutes in ''|*[!0-9]*|0) echo "minutes must be a whole number: $minutes" >&2; exit 64 ;; esac
{ keep; printf '%s\t%s\n' "$target" $(( $(date +%s) + minutes * 60 )); } > "$f.$$" && mv -f "$f.$$" "$f"
[ "$target" = "*" ] && what="All agents muted" || what=Muted
echo "{\"notice\":\"$what for $minutes min\"}"
"""#

    static let herdrFocus = #"""
#!/bin/sh
# ./focus.sh <pane id>: show that agent's pane in herdr and bring its terminal to the front.
# ./focus.sh next: the agent that needs you (blocked first, then done).
set -eu
. ./lib.sh
target=${1:-}
if [ "$target" = next ]; then
  target=$(agents | awk -F '\t' '$2 == "blocked" || $2 == "done" { print $3; exit }')
  [ -n "$target" ] || { echo '{"notice":"No agent needs you"}'; exit 0; }
fi
valid_target "$target"
herdr agent focus "$target" >/dev/null
app=${EUCLID_SETTING_APP-Ghostty}
[ -z "$app" ] || open -a "$app" 2>/dev/null || true
"""#

    static let herdrRead = #"""
#!/bin/sh
# ./read.sh <pane id>: the agent's last 40 lines, live (reloads every 2 s), so you can see what a
# blocked agent is asking without leaving the bar. ↵ copies it; esc goes back to the agents.
set -eu
. ./lib.sh
valid_target "${1:-}"
echo "{\"view\":\"detail\",\"title\":\"What $1 says · newest at the bottom\",\"code\":true,\"reload\":\"./read.sh $1\",\"refresh_seconds\":2}"
herdr agent read "$1" --source recent --lines 40 2>&1
"""#

    static let herdrReply = #"""
#!/bin/sh
# ./reply.sh <pane id> <text>: answer an agent from the bar (`herdr agent prompt`: the text, then Enter).
# Approval prompts differ by agent (Claude's numbered menu, codex's y/n), so you type the answer.
set -eu
. ./lib.sh
valid_target "${1:-}"
text=${2:-}
[ -n "$text" ] || { echo "type an answer first" >&2; exit 64; }
asked=$(question "$1") # read before answering, while the question is still on screen
herdr agent prompt "$1" "$text" >/dev/null
remember "$asked" "$text"
echo '{"notice":"Sent"}'
"""#

    static let herdrAnswers = #"""
#!/bin/sh
# ./answers.sh <pane id>: what the agent is asking, as answers you pick with ↵. Reads its screen:
# a numbered menu (Claude Code's "1. Yes / 2. Yes, and don't ask again") gives one row per choice,
# a [y/n] prompt gives Yes and No; "Type a reply…" is always there for anything else.
# ./answers.sh all: the choices of every agent that needs you, in one live list (answer three in a row).
# ./answers.sh next: all of them when several need you, else the one (none: jumps to one that is done).
set -eu
. ./lib.sh

# choices <pane id> [name]: one row per answer on its screen; with a name, rows say whose answer it is.
choices() {
  screen=$(herdr agent read "$1" --source visible --lines 30 2>/dev/null) || screen=""
  # The last menu on screen: numbering that starts again at 1 replaces the one before (scrollback).
  printf '%s\n' "$screen" | awk '
    { line = $0; sub(/^[ \t│|>❯›»*•]+/, "", line) }
    line ~ /^[1-9][.)] / { n = substr(line, 1, 1); if (n == 1) k = 0; k++; num[k] = n; text[k] = substr(line, 4) }
    END { for (i = 1; i <= k; i++) printf "%s\t%s\n", num[i], text[i] }' > "$tmp"
  if printf '%s\n' "$screen" | tail -n 5 | grep -Eqi '[[(]y/n[])]|[[(]yes/no[])]'; then
    printf 'y\tYes\nn\tNo\n' >> "$tmp"
  fi
  # Asked this before? Mark what you answered then.
  last=$(last_answer "$(printf '%s\n' "$screen" | question_in)")
  while IFS="$tab" read -r n label; do
    jq -cn --arg t "$1" --arg who "${2:-}" --arg n "$n" --arg l "$label" --arg last "$last" '
      ($l | gsub("^\\s+|\\s+$"; "")) as $l
      | {title: (if $who == "" then $l else $who + ": " + $l end),
         subtitle: ("Sends " + $n + (if $n == $last then " · your last answer" else "" end)),
         icon: ({"y": "checkmark", "n": "xmark"}[$n] // ($n + ".circle")), run: ("./reply.sh " + $t + " " + $n),
         id: ("answer:" + (if $who == "" then "" else $t + ":" end) + $n)}'
  done < "$tmp"
}

tab=$(printf '\t')
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
t=${1:-}
if [ "$t" = next ] || [ "$t" = all ]; then
  waiting=$(agents | awk -F '\t' '$2 == "blocked" { print $3 "\t" $6 }')
  if [ "$t" = next ]; then
    case $(printf '%s' "$waiting" | grep -c .) in
      0) exec ./focus.sh next ;;
      1) t=$(printf '%s\n' "$waiting" | cut -f 1) ;;
      *) t=all ;;
    esac
  fi
fi
if [ "$t" = all ]; then
  echo '{"view":"list","title":"Answer All","placeholder":"Pick an answer…","reload":"./answers.sh all","refresh_seconds":2}'
  [ -n "$waiting" ] || { echo '{"title":"No agent needs you","subtitle":"All answered","icon":"checkmark.circle","id":"answer:none"}'; exit 0; }
  printf '%s\n' "$waiting" | while IFS="$tab" read -r target name; do
    case $target in ''|-*|*[!A-Za-z0-9:_.-]*) continue ;; esac
    choices "$target" "$name"
    jq -cn --arg t "$target" --arg who "$name" '{title: ($who + ": Type a reply…"), subtitle: "Anything else, sent as you type it",
      icon: "keyboard", run: ("./reply.sh " + $t + " \"$1\""), id: ("answer:" + $t + ":type"),
      arguments: [{type: "text", placeholder: "Your answer"}]}'
  done
  exit 0
fi
valid_target "$t"
echo "{\"view\":\"list\",\"title\":\"Answer $t\",\"placeholder\":\"Pick an answer…\"}"
choices "$t"
jq -cn --arg t "$t" '{title: "Jump to Pane", subtitle: "See it all in herdr", icon: "arrow.up.right.square",
  run: ("./focus.sh " + $t), id: "answer:focus"}'
jq -cn --arg t "$t" '{title: "Type a reply…", subtitle: "Anything else, sent as you type it", icon: "keyboard",
  run: ("./reply.sh " + $t + " \"$1\""), id: "answer:type",
  arguments: [{type: "text", placeholder: "Your answer"}]}'
"""#

    static let herdrExplain = #"""
#!/bin/sh
# ./explain.sh <pane id>: why herdr gave that agent its status (`herdr agent explain`).
set -eu
. ./lib.sh
valid_target "${1:-}"
echo '{"view":"detail","title":"Why this status","code":true}'
herdr agent explain "$1" 2>&1
"""#

    // MARK: - claude-sessions

    static let claudeSessionsManifest = #"""
name = "Claude Sessions"
description = "Your recent Claude Code sessions by title, folder and age; ↵ resumes one in a terminal where you left it. Reads ~/.claude locally."

[source]
run = "./items.sh"
refresh_minutes = 2

[settings]
limit    = "40"      # sessions shown, newest first
command  = "claude"  # the CLI that resumes: `<command> --resume <id>`
terminal = ""        # empty = a herdr tab if herdr is running, else Ghostty if you have it, else
                     # Terminal; or a command that runs its arguments, e.g. "ghostty-run split"
"""#

    static let claudeSessionsItems = #"""
#!/bin/sh
# Recent sessions, newest first: one row each, titled by Claude Code's own session title
# (else your last prompt). Reads only the lines it needs, so big transcripts stay fast.
# One written to in the last 2 minutes is "active now" (probably open in a terminal already);
# the newest, if touched in the last 12 hours, also shows on the empty bar.
set -eu
command -v jq >/dev/null 2>&1 || { echo "needs jq: brew install jq" >&2; exit 1; }
dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects
[ -d "$dir" ] || exit 0
limit=${EUCLID_SETTING_LIMIT:-40}
case $limit in ''|*[!0-9]*) limit=40 ;; esac
now=$(date +%s)
mtime() { date -r "$1" +%s; }  # macOS and GNU alike
# shellcheck disable=SC2012 # session file names are UUIDs
n=0
ls -t "$dir"/*/*.jsonl 2>/dev/null | head -n "$limit" | while IFS= read -r f; do
  id=$(basename "$f" .jsonl)
  case $id in *[!0-9a-fA-F-]*) continue ;; esac  # not a session
  n=$((n + 1))
  {
    grep -m 1 '"cwd":' "$f" || echo '{}'
    grep '"type":"ai-title"' "$f" | tail -n 1 || true
    grep '"type":"summary"' "$f" | tail -n 1 || true
    grep '"lastPrompt":' "$f" | tail -n 1 || true
  } | jq -cs --arg id "$id" --argjson age "$(( now - $(mtime "$f") ))" --argjson newest "$([ "$n" = 1 ] && echo true || echo false)" '
    def clip: gsub("\\s+"; " ") | if length > 90 then .[:89] + "…" else . end;
    (map(.cwd // empty) | first // "") as $cwd
    | (map(.gitBranch // empty) | first // "") as $branch
    | ((map(.aiTitle // empty) | last) // (map(.summary // empty) | last) // (map(.lastPrompt // empty) | last)
       // ("Session " + $id[:8])) as $title
    | (if $age < 120 then "active now" elif $age < 3600 then "\($age / 60 | floor) min ago"
       elif $age < 86400 then "\($age / 3600 | floor) h ago" else "\($age / 86400 | floor) d ago" end) as $when
    | ($cwd | sub("^" + env.HOME; "~")) as $where
    | {title: ($title | clip),
       subtitle: ([$where, $branch, $when] | map(select(. != "" and . != "HEAD")) | join(" · ")),
       icon: (if $age < 120 then "⚡" else "sparkles" end), run: ("./resume.sh " + $id), id: ("claude:" + $id), label: "Claude",
       suggest: ($newest and $age < 43200),   # the latest session, from today: on the empty bar
       actions: ([{title: "Resume in Terminal", run: ("./resume.sh " + $id), icon: "terminal"},
                  {title: "Copy Session ID", copy: $id, icon: "doc.on.doc"}]
                 + (if $cwd != "" then [{title: "Open Folder", open: $cwd, icon: "folder"}] else [] end))}'
done
"""#

    static let claudeSessionsResume = #"""
#!/bin/sh
# ./resume.sh <session id>: `claude --resume <id>` in a new terminal, in the session's own folder;
# or, when it's already running in a herdr pane, that pane.
set -eu
id=${1:-}
case $id in ''|*[!0-9a-fA-F-]*) echo "usage: resume.sh <session id>" >&2; exit 64 ;; esac
dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects
f=$(ls "$dir"/*/"$id".jsonl 2>/dev/null | head -n 1) || true
[ -n "$f" ] || { echo "no Claude Code session $id" >&2; exit 1; }
cwd=$(grep -m 1 '"cwd":' "$f" | jq -r '.cwd // empty' 2>/dev/null) || true
[ -d "${cwd:-/nonexistent}" ] || cwd=$HOME
cli=${EUCLID_SETTING_COMMAND:-claude}
# herdr names the tab after the session (herdr-run reads this).
HERDR_RUN_LABEL=$(grep '"type":"ai-title"' "$f" | tail -n 1 | jq -r '.aiTitle // empty' 2>/dev/null | cut -c1-40) || true
export HERDR_RUN_LABEL=${HERDR_RUN_LABEL:-$cli}
# Already open in herdr? Its agent_session names this session (exact), or, for a session written to in
# the last 2 minutes, exactly one such agent works in its folder: jump to that pane, not a second copy.
age=$(( $(date +%s) - $(date -r "$f" +%s) ))
if command -v herdr >/dev/null 2>&1 && list=$(herdr agent list 2>/dev/null); then
  panes=$(printf '%s' "$list" | jq -r --arg id "$id" --arg cwd "$cwd" --arg cli "${cli%% *}" --argjson recent "$([ "$age" -lt 120 ] && echo true || echo false)" '
    [(.result.agents // .agents // [])[] | select(.pane_id != null)] as $all
    | ([$all[] | select((.agent_session.value // "") as $v | $v == $id or ($v | endswith("/" + $id + ".jsonl")))]) as $exact
    | if ($exact | length) > 0 then $exact[0].pane_id
      elif $recent then [$all[]
          | select(((.foreground_cwd // .cwd // "") | tostring) == $cwd)
          | select(((.agent // .display_agent // .name // "") | tostring | ascii_downcase) | contains($cli))
          | .pane_id] | if length == 1 then .[0] else empty end
      else empty end' 2>/dev/null) || panes=
  if [ -n "$panes" ] && [ "$(printf '%s\n' "$panes" | wc -l)" -eq 1 ]; then
    case $panes in -*|*[!A-Za-z0-9:_.-]*) ;; *)
      if herdr agent focus "$panes" >/dev/null 2>&1; then
        open -a Ghostty >/dev/null 2>&1 || true
        echo '{"notice":"Already open in herdr: jumped to it"}'
        exit 0
      fi ;;
    esac
  fi
fi
term=${EUCLID_SETTING_TERMINAL:-}
if [ -z "$term" ] && command -v herdr-run >/dev/null 2>&1 && herdr workspace list >/dev/null 2>&1; then
  term="herdr-run tab"   # herdr is running: open it there, where the herdr plugin sees it
elif [ -z "$term" ] && { [ -d /Applications/Ghostty.app ] || [ -d "$HOME/Applications/Ghostty.app" ]; }; then
  term="ghostty-run tab"
fi
if [ -n "$term" ]; then
  # The folder and id are arguments, never part of the command text.
  $term sh -c 'cd "$1" && exec $2 --resume "$3"' sh "$cwd" "$cli" "$id"
else
  osascript - "$cwd" "$cli" "$id" >/dev/null <<'APPLESCRIPT'
on run argv
  tell application "Terminal"
    do script "cd " & quoted form of (item 1 of argv) & " && " & (item 2 of argv) & " --resume " & (item 3 of argv)
    activate
  end tell
end run
APPLESCRIPT
fi
"""#

    // MARK: - handoff

    static let handoffManifest = #"""
name = "Hand off"
description = "A mod: ⇧⌘A on any result opens your coding agent in a new terminal, already told about it: a PR, an issue, a clip, a file, a project. Uses the claude, codex or gemini CLI you're logged into."

[[key]]
key  = "cmd+shift+a"
name = "Hand off to agent"
run  = "./handoff.sh"

[settings]
cli      = ""   # claude, codex or gemini; empty = the first of them on your PATH
terminal = ""   # empty = a herdr tab if herdr is running, else Ghostty if you have it, else
                # Terminal; or a command that runs its arguments, e.g. "ghostty-run split"
"""#

    static let handoffScript = #"""
#!/bin/sh
# ⇧⌘A on a result: your agent CLI in a new terminal, told what the result is and waiting for you.
# Projects and files open in their own folder, so the agent can read the code around them.
# Everything about the result is passed as text, never run.
set -eu
kind=${EUCLID_ITEM_KIND:-} title=${EUCLID_ITEM_TITLE:-} subtitle=${EUCLID_ITEM_SUBTITLE:-}
url=${EUCLID_ITEM_URL:-} path=${EUCLID_ITEM_PATH:-} text=${EUCLID_ITEM_TEXT:-}
[ -n "$title$url$path$text" ] || { echo "select a result first" >&2; exit 1; }

cli=${EUCLID_SETTING_CLI:-}
cli=${cli%% *}
if [ -z "$cli" ]; then
  for c in claude codex gemini; do
    if command -v "$c" >/dev/null 2>&1; then cli=$c; break; fi
  done
fi
case $cli in claude|codex|gemini) ;; *) echo "Hand off needs the claude, codex or gemini CLI (or set [plugin.handoff] cli)" >&2; exit 1 ;; esac

dir=$HOME
if [ -n "$path" ]; then
  if [ -d "$path" ]; then dir=$path; elif [ -e "$path" ]; then dir=$(dirname "$path"); fi
fi

text=$(printf '%s' "$text" | head -c 8000)
prompt="Here is something I'm looking at in my launcher. Read it, say in one line what it is, then wait for my question.

Kind: ${kind:-result}
Title: $title"
[ -z "$subtitle" ] || prompt="$prompt
Details: $subtitle"
[ -z "$url" ] || prompt="$prompt
Link: $url"
[ -z "$path" ] || prompt="$prompt
Path: $path"
[ -z "$text" ] || [ "$text" = "$title" ] || prompt="$prompt

$text"

case $cli in gemini) set -- gemini -i "$prompt" ;; *) set -- "$cli" "$prompt" ;; esac
set -- sh -c 'cd "$1" && shift && exec "$@"' sh "$dir" "$@"
# herdr names the tab after the result, not "sh" (herdr-run reads this).
HERDR_RUN_LABEL=$(printf '%s' "${title:-${kind:-$cli}}" | tr '\n' ' ' | cut -c1-40)
export HERDR_RUN_LABEL

term=${EUCLID_SETTING_TERMINAL:-}
if [ -z "$term" ] && command -v herdr-run >/dev/null 2>&1 && herdr workspace list >/dev/null 2>&1; then
  term="herdr-run tab"   # herdr is running: open it there, where the herdr plugin sees it
elif [ -z "$term" ] && { [ -d /Applications/Ghostty.app ] || [ -d "$HOME/Applications/Ghostty.app" ]; }; then
  term="ghostty-run tab"
fi
if [ -n "$term" ]; then
  $term "$@"
else
  # Terminal.app runs a command line: quote each argument for the shell, then for AppleScript.
  line=$(for a in "$@"; do printf "'%s' " "$(printf '%s' "$a" | sed "s/'/'\\\\''/g")"; done)
  osascript - "$line" <<'APPLESCRIPT' >/dev/null
on run argv
  tell application "Terminal"
    do script (item 1 of argv)
    activate
  end tell
end run
APPLESCRIPT
fi
"""#
}
