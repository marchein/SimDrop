#!/bin/bash
# Sucht auf diesem Mac das Developer-ID-Zertifikat und den App-Store-Connect-API-Key
# und speichert sie als GitHub-Actions-Secrets. Die Schlüssel verlassen den Mac
# nur über `gh secret set` (verschlüsselt an GitHub).
#
# Voraussetzung: gh (brew install gh) und gh auth login
# Aufruf im Repo-Ordner: ./scripts/setup-signing-secrets.sh
set -euo pipefail

OPENSSL=/usr/bin/openssl   # LibreSSL von macOS: erzeugt .p12, die `security import` versteht

# --- Vorbedingungen ---------------------------------------------------------
command -v gh >/dev/null || { echo "gh fehlt: brew install gh && gh auth login" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Bitte zuerst: gh auth login" >&2; exit 1; }

REPO="${REPO:-$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo marchein/SimDrop)}"
echo "Ziel-Repo: $REPO"

WORK=$(mktemp -d)
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

choose() {  # choose "<Liste>" -> gibt gewählte Zeile aus
    local list="$1" count
    count=$(printf '%s\n' "$list" | wc -l | tr -d ' ')
    if (( count == 1 )); then printf '%s\n' "$list"; return; fi
    printf '%s\n' "$list" | nl -w2 -s') ' >&2
    read -rp "Welche Nummer? " n
    printf '%s\n' "$list" | sed -n "${n}p"
}

# --- 1. Developer-ID-Zertifikat ---------------------------------------------
echo
echo "==> Suche „Developer ID Application“ im Schlüsselbund"
IDENTITIES=$(security find-identity -v -p codesigning | grep "Developer ID Application" || true)
if [[ -z "$IDENTITIES" ]]; then
    echo "Kein Developer-ID-Zertifikat gefunden." >&2
    echo "Anlegen: Xcode → Settings → Accounts → Team → Manage Certificates → + → Developer ID Application" >&2
    exit 1
fi
LINE=$(choose "$IDENTITIES")
HASH=$(echo "$LINE" | awk '{print toupper($2)}')
NAME=$(echo "$LINE" | sed -E 's/.*"(.*)"/\1/')
echo "Gefunden: $NAME"

# passendes Zertifikat (über SHA-1) als PEM holen
security find-certificate -a -Z -p -c "Developer ID Application" \
  | awk -v h="$HASH" '
      /^SHA-1 hash:/ { grab = (toupper($3) == h) }
      grab && /BEGIN CERTIFICATE/ { p = 1 }
      p { print }
      p && /END CERTIFICATE/ { exit }' > "$WORK/cert.pem"
[[ -s "$WORK/cert.pem" ]] || { echo "Zertifikat konnte nicht gelesen werden." >&2; exit 1; }

# Versuch 1: automatisch aus dem Schlüsselbund exportieren und den passenden Schlüssel heraussuchen
auto_export() {
    export TMP_PASS
    TMP_PASS=$($OPENSSL rand -hex 16)
    security export -k "$HOME/Library/Keychains/login.keychain-db" -t identities -f pkcs12 \
        -P "$TMP_PASS" -o "$WORK/all.p12" 2>"$WORK/export.err" || return 1
    $OPENSSL pkcs12 -in "$WORK/all.p12" -passin env:TMP_PASS -nocerts -nodes -out "$WORK/keys.pem" 2>/dev/null || return 1

    awk -v dir="$WORK" '
        /BEGIN .*PRIVATE KEY/ { n++; f = sprintf("%s/key%d.pem", dir, n) }
        f { print > f }
        /END .*PRIVATE KEY/ { close(f); f = "" }' "$WORK/keys.pem"

    local cert_pub key=""
    cert_pub=$($OPENSSL x509 -in "$WORK/cert.pem" -noout -pubkey)
    for k in "$WORK"/key*.pem; do
        [[ -e "$k" ]] || continue
        if [[ "$($OPENSSL pkey -in "$k" -pubout 2>/dev/null)" == "$cert_pub" ]]; then key="$k"; break; fi
    done
    [[ -n "$key" ]] || { echo "Privater Schlüssel nicht im Export enthalten." > "$WORK/export.err"; return 1; }

    # neue .p12 nur mit dieser einen Identität
    P12_PASS=$($OPENSSL rand -base64 24)
    export P12_PASS
    $OPENSSL pkcs12 -export -inkey "$key" -in "$WORK/cert.pem" -name "$NAME" \
        -out "$WORK/devid.p12" -passout env:P12_PASS
    P12_FILE="$WORK/devid.p12"
}

echo
echo "macOS fragt jetzt evtl. nach deinem Schlüsselbund-Passwort („Erlauben“)."
if auto_export; then
    echo "✓ Zertifikat automatisch exportiert"
else
    echo "Automatischer Export ging nicht: $(cat "$WORK/export.err" 2>/dev/null)"
    echo
    echo "Bitte einmal von Hand exportieren:"
    echo "  1. Schlüsselbundverwaltung öffnen → links „Anmeldung“ → oben „Meine Zertifikate“"
    echo "  2. Rechtsklick auf „${NAME}“ → „… exportieren“"
    echo "  3. Format „Persönlicher Informationsaustausch (.p12)“, Passwort vergeben, speichern"
    echo
    read -rp "Pfad zur .p12 (Datei einfach ins Terminal ziehen): " P12_FILE
    # Drag & Drop liefert ggf. Anführungszeichen, \-escapte Leerzeichen und ein Leerzeichen am Ende
    P12_FILE=$(printf '%s' "$P12_FILE" | sed -e 's/[[:space:]]*$//' -e "s/^'//; s/'$//" -e 's/\\ / /g')
    P12_FILE="${P12_FILE/#\~/$HOME}"
    [[ -f "$P12_FILE" ]] || { echo "Datei nicht gefunden: $P12_FILE" >&2; exit 1; }
    read -rsp "Passwort der .p12: " P12_PASS; echo
    export P12_PASS
    if ! $OPENSSL pkcs12 -in "$P12_FILE" -passin env:P12_PASS -noout 2>/dev/null; then
        echo "Hinweis: Die .p12 ließ sich lokal nicht prüfen (falsches Passwort oder neueres Format). Ich lade sie trotzdem hoch."
    fi
fi

base64 -i "$P12_FILE" | gh secret set DEVELOPER_ID_CERT_P12 --repo "$REPO"
printf '%s' "$P12_PASS"     | gh secret set DEVELOPER_ID_CERT_PASSWORD --repo "$REPO"
echo "✓ Zertifikat-Secrets gesetzt"

# --- 2. App-Store-Connect-API-Key (Notarisierung) ---------------------------
echo
echo "==> Suche AuthKey_*.p8"
P8_LIST=$(find ./private_keys ~/private_keys ~/.private_keys ~/.appstoreconnect/private_keys \
               ~/Downloads ~/Documents ~/Desktop \
               -maxdepth 2 -name 'AuthKey_*.p8' 2>/dev/null | sort -u || true)

if [[ -n "$P8_LIST" ]]; then
    P8=$(choose "$P8_LIST")
else
    echo "Keine AuthKey_*.p8 gefunden."
    echo "Anlegen: App Store Connect → Benutzer und Zugriff → Integrationen → Team-Schlüssel → + (Rolle: Developer)."
    echo "Die .p8 lässt sich nur EINMAL herunterladen – danach z. B. nach ~/.appstoreconnect/private_keys legen."
    read -rp "Pfad zur .p8 (leer = überspringen): " P8
fi

if [[ -n "${P8:-}" ]]; then
    KEY_ID=$(basename "$P8" .p8); KEY_ID=${KEY_ID#AuthKey_}
    echo "Key-ID: $KEY_ID ($P8)"
    echo "Die Issuer-ID steht in App Store Connect → Benutzer und Zugriff → Integrationen über der Schlüsselliste."
    read -rp "Issuer-ID: " ISSUER
    [[ -n "$ISSUER" ]] || { echo "Issuer-ID fehlt." >&2; exit 1; }

    gh secret set NOTARY_API_KEY       --repo "$REPO" < "$P8"
    printf '%s' "$KEY_ID" | gh secret set NOTARY_API_KEY_ID    --repo "$REPO"
    printf '%s' "$ISSUER" | gh secret set NOTARY_API_ISSUER_ID --repo "$REPO"
    echo "✓ Notarisierungs-Secrets gesetzt"

    read -rp "Auch lokal als notarytool-Profil „SimDrop“ speichern? [j/N] " yn
    if [[ "$yn" =~ ^[jJyY]$ ]]; then
        xcrun notarytool store-credentials SimDrop --key "$P8" --key-id "$KEY_ID" --issuer "$ISSUER"
    fi
fi

echo
gh secret list --repo "$REPO"
