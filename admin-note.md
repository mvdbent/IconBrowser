# IconBrowser

## Release Workflow

Gestandaardiseerd proces voor het maken van releases om consistentie te garanderen.

### Stap 1: Ontwikkeling

**Branch naming:**
```
feature/<feature-naam>       # Voor nieuwe features
fix/<bug-naam>              # Voor bug fixes
refactor/<gebied>           # Voor refactoring
```

**Commit messages:**
- Gebruik beschrijvende titels in present tense
- Eindigt altijd met: `Co-Authored-By: Claude Sonnet 4.5 <noreply@anthropic.com>`
- Voorbeelden:
  - `Add AppCatalog source with 1,902 macOS app icons`
  - `Fix variant appearance switching for Light/Dark modes`
  - `Refactor source loading with conditional TaskGroup`

### Stap 2: Voorbereiding Release

**Checklist:**
1. ✅ Verifieer dat alle nieuwe features werken
2. ✅ Check README.md voor updates (icon count, features, etc.)
3. ✅ Bepaal nieuw versienummer (volg [Semantic Versioning](https://semver.org)):
   - **Patch** (1.0.x): Bug fixes, kleine verbeteringen
   - **Minor** (1.x.0): Nieuwe features, backwards compatible
   - **Major** (x.0.0): Breaking changes
4. ✅ Schrijf release notes in `ReleaseNotes/<versie>.md` (zie format hieronder) en commit dit **vóór** het taggen. Dit bestand komt in het Sparkle-updatevenster; zonder dit bestand staat daar "See the release page for details."

**Release Notes Format:**
```markdown
What's new in Icon Browser <version>

<Korte samenvatting (1-3 bullet points) van hoofdfeatures>
• Feature 1: Beschrijving met impact voor gebruiker
• Feature 2: Beschrijving met impact voor gebruiker
• Feature 3: Beschrijving met impact voor gebruiker

<Optioneel: Gedetailleerde sectie per feature met subsectie>
### Feature Name
- Detail 1
- Detail 2
```

**Voorbeeld:**
```markdown
What's new in Icon Browser 1.0.5

Improved UI and feedback: Conditional source loading with improved performance
Advanced filtering: Structured filter menu with Variants and Icon Collections sections
New Settings: Enable/disable icon sources to customize your library

AppCatalog integration: Added 1,902 macOS app icons from AppCatalog.cloud
• Includes popular apps like Safari, Xcode, Slack, and many more
• High-quality PNG icons for native macOS apps
```

### Stap 3: Version Bump

**In Xcode project:**
```bash
# Update MARKETING_VERSION in project.pbxproj
sed -i '' 's/MARKETING_VERSION = 1.0.4;/MARKETING_VERSION = 1.0.5;/g' IconBrowser.xcodeproj/project.pbxproj

# Commit version bump
git add IconBrowser.xcodeproj/project.pbxproj
git commit -m "Bump version to 1.0.5

Co-Authored-By: Claude Sonnet 4.5 <noreply@anthropic.com>"
```

### Stap 4: Merge naar Main

```bash
# Zorg dat je op main branch bent
git checkout main

# Merge feature branch (fast-forward voorkeur)
git merge <feature-branch> --no-edit

# Verwijder feature branch lokaal
git branch -d <feature-branch>
```

### Stap 5: Tag en Push

**Tag aanmaken:**
```bash
# Maak annotated tag met release notes
git tag -a v1.0.5 -m "What's new in Icon Browser 1.0.5

Improved UI and feedback: Conditional source loading with improved performance
Advanced filtering: Structured filter menu with Variants and Icon Collections sections
New Settings: Enable/disable icon sources to customize your library

AppCatalog integration: Added 1,902 macOS app icons from AppCatalog.cloud
• Includes popular apps like Safari, Xcode, Slack, and many more
• High-quality PNG icons for native macOS apps"

# Verifieer tag
git tag -n20 v1.0.5
```

**Push naar GitHub:**
```bash
# Push main branch
git push origin main

# Push tag (triggert automatisch GitHub Release workflow)
git push origin v1.0.5
```

### Stap 6: Verificatie

**Na push controleren:**
1. ✅ Check [GitHub Actions](https://github.com/mvdbent/IconBrowser/actions) - Release workflow moet succesvol zijn
2. ✅ Check [Releases](https://github.com/mvdbent/IconBrowser/releases) - Nieuwe release moet zichtbaar zijn
3. ✅ Verifieer dat `.pkg` bestand beschikbaar is als download
4. ✅ Test de Sparkle update in de app (indien mogelijk)

### Naming Conventions

**Commits op main branch:**
- Altijd beschrijvend en in present tense
- Format: `<Actie> <wat> <optioneel: extra context>`
- Voorbeelden:
  - ✅ `Add source management system with live toggle functionality`
  - ✅ `Enable all sources by default including AppCatalog`
  - ✅ `Bump version to 1.0.5`
  - ❌ `Version bump` (te vaag)
  - ❌ `Merge pull request #4` (niet informatief genoeg)

**Tags:**
- Format: `v<major>.<minor>.<patch>[-<prerelease>]`
- Voorbeelden:
  - `v1.0.5` (stable release)
  - `v1.0.0-rc1` (release candidate)
  - `v2.0.0-beta.1` (beta release)

**Release titels (op GitHub):**
- Automatisch gegenereerd uit tag message
- Format: `What's new in Icon Browser <version>`
- Consistent gebruik van dezelfde structuur

### Consistency Checklist

Voor elke release:
- [ ] Commit messages zijn beschrijvend en consistent
- [ ] Version bump commit volgt format: "Bump version to X.Y.Z"
- [ ] `ReleaseNotes/<versie>.md` bestaat en is gecommit vóór de tag
- [ ] Tag message bevat volledige release notes
- [ ] Release notes volgen gestandaardiseerd format
- [ ] README.md is up-to-date (indien nodig)
- [ ] Geen merge commit messages als release titels
- [ ] GitHub Release is automatisch aangemaakt
- [ ] `.pkg` bestand is beschikbaar voor download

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
