# IconBrowser


## Release maken

IconBrowser wordt buiten de App Store verspreid als een gesigneerde en genotariseerde `.pkg` (Developer ID).

### Lokaal

```sh
./scripts/release.sh            # versie uit MARKETING_VERSION
./scripts/release.sh 1.2.0      # of een expliciete versie
SKIP_NOTARIZE=1 ./scripts/release.sh   # alleen bouwen en signen
```

Benodigd op de Mac:
- In de sleutelhanger: "Developer ID Application: McTwo (65739Z4H95)" en "Developer ID Installer: McTwo (65739Z4H95)".
- Een notarytool-profiel `IconBrowser-notary`:
  `xcrun notarytool store-credentials "IconBrowser-notary" --apple-id <apple-id> --team-id 65739Z4H95 --password <app-specifiek-wachtwoord>`

Het resultaat staat in `build/release/IconBrowser-<versie>.pkg`, samen met een `.sha256`-bestand.

### Via GitHub Actions

1. Zorg dat deze repository secrets bestaan: `DEVELOPER_ID_APP_P12_BASE64`, `DEVELOPER_ID_INSTALLER_P12_BASE64`, `P12_PASSWORD`, `KEYCHAIN_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_PASSWORD`, `NOTARY_TEAM_ID`.
2. Controleer ze eenmalig met de workflow **Check signing secrets** (Actions → Run workflow).
3. Push een tag om een release te maken:
   ```sh
   git tag v1.0.0
   git push origin v1.0.0
   ```
   De workflow **Release** bouwt, signt, notariseert en publiceert de `.pkg` als GitHub Release. Tags met een `-` (bijv. `v1.0.0-rc1`) worden als pre-release gepubliceerd.

## Updates (Sparkle)

Icon Browser updates itself with [Sparkle](https://sparkle-project.org). Each release publishes an `appcast.xml`; the app reads it from
`https://github.com/mvdbent/IconBrowser/releases/latest/download/appcast.xml`, so only the newest non-prerelease is offered.

- **Release notes** shown in the update alert come from `ReleaseNotes/<version>.md` (headings, bullets, **bold**).
- **Signing key**: updates are signed with an EdDSA key. Locally it lives in the login keychain (created with Sparkle's `generate_keys`);
  in CI it's the secret `SPARKLE_ED_PRIVATE_KEY`. Keep a backup: without this key existing installs can't be updated.
- **Build number** (`CFBundleVersion`) is the commit count of the released commit, so it always increases.
