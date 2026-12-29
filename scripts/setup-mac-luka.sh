#!/bin/bash
# RustDesk fork (lbrsilva/rustdesk, branch luka) setup para macOS Apple Silicon.
# Instala o build assinado ad-hoc do fork, configura o servidor luka-server,
# instala daemon + agente --server (background + barra de menus) e o sync de favoritos.
set -euo pipefail

RELEASE_URL="https://github.com/lbrsilva/rustdesk/releases/download/v1.5.5-luka1/rustdesk-1.5.5-aarch64-luka1.dmg"
DMG_SHA256="68ab6961d60aa7f0e7b79a94e4a00dc2245ae6f3255009a812d45728435c4107"
SERVER_HOST="192.168.15.210"
SERVER_KEY="v+c0nAAZvphYdxb07qHOCI9qce2qojv5h3l+tnArb1A="
RD_APP="/Applications/RustDesk.app"
RD_BIN="$RD_APP/Contents/MacOS/RustDesk"
PREFS="$HOME/Library/Preferences/com.carriez.RustDesk"
TOOLS="$HOME/Library/Application Support/RustDeskTools"
AGENTS="$HOME/Library/LaunchAgents"
GUI_DOMAIN="gui/$(id -u)"

say() { printf '%s\n' "$*"; }

if [ "$(uname -s)" != "Darwin" ]; then echo "Somente macOS." >&2; exit 1; fi
if [ "$(uname -m)" != "arm64" ]; then echo "Este build e arm64 (Apple Silicon); arquitetura atual: $(uname -m)." >&2; exit 1; fi
if [ "$(id -u)" -eq 0 ]; then echo "Rode como o seu usuario normal, sem sudo." >&2; exit 1; fi

say "==> Senha de administrador"
sudo -v

mkdir -p "$AGENTS" "$TOOLS"

say "==> Parando RustDesk e removendo helper antigo"
launchctl bootout "$GUI_DOMAIN/com.carriez.RustDesk_server" 2>/dev/null || true
launchctl bootout "$GUI_DOMAIN/com.luka.rustdesk.cmdw" 2>/dev/null || true
pkill -f 'RustDeskCmdW.app' 2>/dev/null || true
pkill -f "$RD_BIN" 2>/dev/null || true
sleep 1
rm -f "$AGENTS/com.luka.rustdesk.cmdw.plist" "$TOOLS/rdcmdw" "$TOOLS/cmdw-status" "$TOOLS/cmdw.log"
rm -rf "$HOME/Applications/RustDeskCmdW.app"
if defaults read com.carriez.rustdesk NSUserKeyEquivalents 2>/dev/null | grep -q '"Hide RustDesk"'; then
  defaults delete com.carriez.rustdesk NSUserKeyEquivalents 2>/dev/null || true
fi

say "==> Baixando RustDesk fork luka1"
TMPD="$(mktemp -d)"
trap 'hdiutil detach "$TMPD/mnt" >/dev/null 2>&1 || true; rm -rf "$TMPD"' EXIT
curl -fL --retry 3 --connect-timeout 15 -o "$TMPD/rustdesk.dmg" "$RELEASE_URL"
echo "$DMG_SHA256  $TMPD/rustdesk.dmg" | shasum -a 256 -c -

mkdir -p "$TMPD/mnt"
hdiutil attach -nobrowse -readonly -mountpoint "$TMPD/mnt" "$TMPD/rustdesk.dmg" >/dev/null
rm -rf "$RD_APP"
cp -R "$TMPD/mnt/RustDesk.app" /Applications/
xattr -dr com.apple.quarantine "$RD_APP" 2>/dev/null || true
codesign --verify --deep --strict "$RD_APP"
hdiutil detach "$TMPD/mnt" >/dev/null 2>&1 || true
rm -rf "$TMPD"
trap - EXIT
say "    app instalado e assinatura verificada"

say "==> Instalando servico de sistema (background + barra de menus)"
sudo tee /Library/LaunchDaemons/com.carriez.RustDesk_service.plist >/dev/null <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
    <dict>
        <key>Label</key>
        <string>com.carriez.RustDesk_service</string>

	<key>AssociatedBundleIdentifiers</key>
	<string>com.carriez.rustdesk</string>
    
        <key>KeepAlive</key>
        <true/>
        <key>ThrottleInterval</key>
        <integer>1</integer>
        <key>ProgramArguments</key>
        <array>
        <string>/Applications/RustDesk.app/Contents/MacOS/service</string>
        </array>
        <key>RunAtLoad</key>
        <true/>
        <key>WorkingDirectory</key>
        <string>/Applications/RustDesk.app/Contents/MacOS/</string>
        <key>StandardErrorPath</key>
        <string>/var/log/rustdesk_service.err</string>
        <key>StandardOutPath</key>
        <string>/var/log/rustdesk_service.out</string>
    </dict>
</plist>
PLIST

sudo tee /Library/LaunchAgents/com.carriez.RustDesk_server.plist >/dev/null <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
    <dict>
        <key>Label</key>
        <string>com.carriez.RustDesk_server</string>

	<key>AssociatedBundleIdentifiers</key>
	<string>com.carriez.rustdesk</string>
    
        <key>LimitLoadToSessionType</key>
        <array>
          <string>LoginWindow</string>
          <string>Aqua</string>
        </array>
        <key>KeepAlive</key>
        <dict>
            <key>SuccessfulExit</key>
            <false />
            <key>AfterInitialDemand</key>
            <false />
        </dict>
        <key>ThrottleInterval</key>
        <integer>1</integer>
        <key>RunAtLoad</key>
        <true />
        <key>ProgramArguments</key>
        <array>
            <string>/Applications/RustDesk.app/Contents/MacOS/RustDesk</string>
            <string>--server</string>
        </array>
        <key>WorkingDirectory</key>
        <string>/Applications/RustDesk.app/Contents/MacOS/</string>
        <key>ProcessType</key>
        <string>Interactive</string>
    </dict>
</plist>
PLIST

sudo chown root:wheel /Library/LaunchDaemons/com.carriez.RustDesk_service.plist /Library/LaunchAgents/com.carriez.RustDesk_server.plist

if [ ! -f "$PREFS/RustDesk2.toml" ]; then
  say "==> Inicializando configuracao do RustDesk"
  sudo launchctl bootout system/com.carriez.RustDesk_service 2>/dev/null || true
  sudo launchctl bootstrap system /Library/LaunchDaemons/com.carriez.RustDesk_service.plist 2>/dev/null || \
    sudo launchctl load -w /Library/LaunchDaemons/com.carriez.RustDesk_service.plist
  launchctl bootstrap "$GUI_DOMAIN" /Library/LaunchAgents/com.carriez.RustDesk_server.plist 2>/dev/null || \
    launchctl load -w /Library/LaunchAgents/com.carriez.RustDesk_server.plist
  open -a "$RD_APP"
  for _ in $(seq 1 30); do
    if [ -f "$PREFS/RustDesk2.toml" ]; then break; fi
    sleep 1
  done
  sleep 2
  pkill -f "$RD_BIN" 2>/dev/null || true
  sleep 1
fi
if [ ! -f "$PREFS/RustDesk2.toml" ]; then
  echo "Erro: RustDesk nao criou $PREFS/RustDesk2.toml" >&2
  exit 1
fi

set_toml_option() {
  local file="$1" key="$2" val="$3"
  KEY="$key" VAL="$val" /usr/bin/perl -0777 -i -pe '
    my $k = $ENV{KEY};
    my $v = $ENV{VAL};
    my $line = "$k = \x27$v\x27";
    if (/^\[options\]\s*\n(.*?)(?=^\[|\z)/ms) {
      my $body = $1;
      if ($body =~ /^\Q$k\E\s*=.*$/m) {
        $body =~ s/^\Q$k\E\s*=.*$/$line/m;
      } else {
        $body .= "\n" unless $body =~ /\n\z/;
        $body .= "$line\n";
      }
      s/^\[options\]\s*\n.*?(?=^\[|\z)/"[options]\n" . $body/mse;
    } else {
      s/\z/\n[options]\n$line\n/;
    }
  ' "$file"
}

say "==> Configurando servidor $SERVER_HOST"
set_toml_option "$PREFS/RustDesk2.toml" "custom-rendezvous-server" "$SERVER_HOST"
set_toml_option "$PREFS/RustDesk2.toml" "key" "$SERVER_KEY"

sudo mkdir -p /var/root/Library/Preferences/com.carriez.RustDesk
for f in RustDesk.toml RustDesk2.toml; do
  if [ -f "$PREFS/$f" ]; then
    sudo cp "$PREFS/$f" /var/root/Library/Preferences/com.carriez.RustDesk/
  fi
done

sudo launchctl bootout system/com.carriez.RustDesk_service 2>/dev/null || true
sudo launchctl bootstrap system /Library/LaunchDaemons/com.carriez.RustDesk_service.plist 2>/dev/null || \
  sudo launchctl load -w /Library/LaunchDaemons/com.carriez.RustDesk_service.plist
launchctl bootout "$GUI_DOMAIN/com.carriez.RustDesk_server" 2>/dev/null || true
launchctl bootstrap "$GUI_DOMAIN" /Library/LaunchAgents/com.carriez.RustDesk_server.plist 2>/dev/null || \
  launchctl load -w /Library/LaunchAgents/com.carriez.RustDesk_server.plist

say "==> Instalando sincronizacao de favoritos (luka-server)"
cat > "$TOOLS/rustdesk-favorites-sync.sh" <<'SYNC'
#!/bin/bash
set -u

TOOLS_DIR="$HOME/Library/Application Support/RustDeskTools"
CA_FILE="$TOOLS_DIR/luka-root.crt"
STATE_FILE="$TOOLS_DIR/favorites-state.txt"
LOCAL_TOML="$HOME/Library/Preferences/com.carriez.RustDesk/RustDesk_local.toml"
FAV_URL="https://server.luka/rustdesk-fav"
FAV_TOKEN="59bc6f951d4d185f1ed6899b49327ed8b95367a545f22b31"
RD_GUI="/Applications/RustDesk.app/Contents/MacOS/RustDesk"

command -v curl >/dev/null 2>&1 || exit 0
PERL=/usr/bin/perl
[ -x "$PERL" ] || PERL=$(command -v perl 2>/dev/null || true)
[ -n "$PERL" ] || exit 0

mkdir -p "$TOOLS_DIR" 2>/dev/null || exit 0
WORK=$(mktemp -d "${TMPDIR:-/tmp}/rdfav.XXXXXX") || exit 0
trap 'rm -rf "$WORK"' EXIT

CURL_ARGS=(-fsS --connect-timeout 3 --max-time 6)

fetch_ca() {
    local tmp="$CA_FILE.tmp.$$"
    if curl -fsS --connect-timeout 3 --max-time 6 -o "$tmp" http://server.luka/caddy-root.crt 2>/dev/null || \
       curl -fsS --connect-timeout 3 --max-time 6 --resolve server.luka:80:192.168.15.210 -o "$tmp" http://server.luka/caddy-root.crt 2>/dev/null; then
        if grep -q "BEGIN CERTIFICATE" "$tmp"; then
            mv "$tmp" "$CA_FILE" && return 0
        fi
    fi
    rm -f "$tmp"
    return 1
}

[ -s "$CA_FILE" ] || fetch_ca
if [ -s "$CA_FILE" ]; then CURL_ARGS+=(--cacert "$CA_FILE"); fi

fav_curl() {
    curl "${CURL_ARGS[@]}" "$@" 2>/dev/null || curl "${CURL_ARGS[@]}" --resolve server.luka:443:192.168.15.210 "$@" 2>/dev/null
}

norm() {
    tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v '^$' || true
}

read_local_fav() {
    "$PERL" -0777 -ne '
        if (/^fav\s*=\s*\[(.*?)\]/ms) {
            my @ids = $1 =~ /[\x22\x27]([^\x22\x27]+)[\x22\x27]/g;
            print join("\n", @ids), @ids ? "\n" : "";
        }
    ' "$LOCAL_TOML" 2>/dev/null
}

write_local_fav() {
    local list_file="$1"
    local ids tmp
    ids=$(cat "$list_file")
    tmp=$(mktemp "$WORK/local.XXXXXX") || return 1
    if [ ! -f "$LOCAL_TOML" ]; then
        mkdir -p "$(dirname "$LOCAL_TOML")" || { rm -f "$tmp"; return 1; }
        {
            printf 'fav = [\n'
            while IFS= read -r id; do
                [ -n "$id" ] || continue
                printf "    '%s',\n" "$id"
            done < "$list_file"
            printf ']\n'
        } > "$tmp" || { rm -f "$tmp"; return 1; }
        chmod 600 "$tmp"
        mv "$tmp" "$LOCAL_TOML"
        return 0
    fi
    FAV_IDS="$ids" "$PERL" -0777 -pe '
        my $ids = $ENV{FAV_IDS} // "";
        my @ids = grep { length } split /\n/, $ids;
        my $block = "fav = [\n" . join("", map { "    \x27$_\x27,\n" } @ids) . "]";
        if (/^fav\s*=\s*\[.*?\]/ms) {
            s/^fav\s*=\s*\[.*?\]/$block/ms;
        } elsif (/^\[/m) {
            s/^(?=\[)/$block\n\n/m;
        } else {
            $_ = $block . "\n" . $_;
        }
    ' "$LOCAL_TOML" > "$tmp" || { rm -f "$tmp"; return 1; }
    chmod 600 "$tmp"
    mv "$tmp" "$LOCAL_TOML"
}

gui_running() {
    ps -axo command= 2>/dev/null | awk -v bin="$RD_GUI" '$0 == bin || $0 == bin " " { found=1 } END { exit found ? 0 : 1 }'
}

contains() { grep -Fxq -- "$1" "$2"; }

push_remote() {
    local f="$1"
    fav_curl -X PUT -H "Authorization: Bearer $FAV_TOKEN" -H "Content-Type: text/plain" --data-binary @"$f" -o /dev/null "$FAV_URL"
}

save_state() {
    norm < "$1" > "$STATE_FILE.tmp" && mv "$STATE_FILE.tmp" "$STATE_FILE"
}

L="$WORK/local"; R="$WORK/remote"; S="$WORK/state"
: > "$L"; : > "$R"; : > "$S"

fav_curl -H "Authorization: Bearer $FAV_TOKEN" -o "$WORK/remote.raw" "$FAV_URL" || exit 0
norm < "$WORK/remote.raw" > "$R"
read_local_fav | norm > "$L"

state_exists=0
if [ -f "$STATE_FILE" ]; then
    state_exists=1
    norm < "$STATE_FILE" > "$S"
fi

if [ "$state_exists" -eq 0 ]; then
    if [ ! -s "$L" ]; then
        if [ -s "$R" ]; then
            if ! gui_running; then
                write_local_fav "$R" && save_state "$R"
            fi
        else
            : > "$STATE_FILE"
        fi
        exit 0
    fi
    cp "$R" "$WORK/new"
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        contains "$id" "$WORK/new" || printf '%s\n' "$id" >> "$WORK/new"
    done < "$L"
    if push_remote "$WORK/new"; then
        if ! cmp -s "$WORK/new" "$L" && ! gui_running; then
            write_local_fav "$WORK/new" || true
        fi
        save_state "$WORK/new"
    fi
    exit 0
fi

if ! cmp -s "$L" "$S"; then
    : > "$WORK/added"; : > "$WORK/removed"
    while IFS= read -r id; do [ -n "$id" ] || continue; contains "$id" "$S" || printf '%s\n' "$id" >> "$WORK/added"; done < "$L"
    while IFS= read -r id; do [ -n "$id" ] || continue; contains "$id" "$L" || printf '%s\n' "$id" >> "$WORK/removed"; done < "$S"
    cp "$R" "$WORK/new"
    if [ -s "$WORK/removed" ]; then
        grep -vxF -f "$WORK/removed" "$WORK/new" > "$WORK/new2" || true
        mv "$WORK/new2" "$WORK/new"
    fi
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        contains "$id" "$WORK/new" || printf '%s\n' "$id" >> "$WORK/new"
    done < "$WORK/added"
    if push_remote "$WORK/new"; then
        if ! cmp -s "$WORK/new" "$L" && ! gui_running; then
            write_local_fav "$WORK/new" || true
        fi
        save_state "$WORK/new"
    fi
else
    if ! cmp -s "$R" "$S"; then
        if ! gui_running; then
            write_local_fav "$R" && save_state "$R"
        fi
    fi
fi
exit 0
SYNC
chmod 755 "$TOOLS/rustdesk-favorites-sync.sh"

launchctl bootout "$GUI_DOMAIN/com.luka.rustdesk.favorites" 2>/dev/null || true
cat > "$AGENTS/com.luka.rustdesk.favorites.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.luka.rustdesk.favorites</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$TOOLS/rustdesk-favorites-sync.sh</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>StartInterval</key>
    <integer>5</integer>
</dict>
</plist>
PLIST
launchctl bootstrap "$GUI_DOMAIN" "$AGENTS/com.luka.rustdesk.favorites.plist" 2>/dev/null || \
  launchctl load -w "$AGENTS/com.luka.rustdesk.favorites.plist"
bash "$TOOLS/rustdesk-favorites-sync.sh" >/dev/null 2>&1 || true

sleep 1
open -a "$RD_APP"
sleep 2
say ""
say "==> Pronto: RustDesk fork em background com icone na barra de menus."
say "    Favoritos: $(tr '\n' ' ' < "$TOOLS/favorites-state.txt" 2>/dev/null || true)"
say "    Agente: $(launchctl list | grep com.carriez.RustDesk_server || true)"
say "    Se o macOS pedir ou o app mostrar cartao de permissao, autorize em"
say "    Ajustes do Sistema > Privacidade e Seguranca > Gravacao de Tela e Monitoramento de Entrada."
