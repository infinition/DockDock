<div align="center">

<img src=".github/dockdock.png" alt="DockDock" width="160" />

# DockDock

**A native multi-drawer secondary dock that slides out above the macOS Dock on scroll.**

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform: macOS 14+](https://img.shields.io/badge/macOS-14%2B-black.svg)](https://www.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-orange.svg)](https://swift.org)
[![CI](https://github.com/infinition/DockDock/actions/workflows/ci.yml/badge.svg)](https://github.com/infinition/DockDock/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/infinition/DockDock)](https://github.com/infinition/DockDock/releases)

[English](#english) | [Français](#francais)

</div>

---

<a id="english"></a>

## English

### Overview

DockDock adds a hidden, multi-drawer frosted-glass dock directly above your always-visible macOS Dock. Keep your system Dock minimal while storing secondary applications, project folders, and files in swipeable drawers right where your cursor already goes.

- **Scroll up on the macOS Dock**: reveals DockDock smoothly from behind the native Dock. Scrolling up a second time while DockDock is open optionally fills the active window (`Fn+Ctrl+F`), switches an already-filled window to native Full Screen (`Fn+F`), and returns a Full Screen window back to filled size.
- **Swipe left or right on DockDock** (2-finger trackpad gesture or `Shift` + mouse wheel): switches between custom drawers with a horizontal slide transition.
- **Scroll down, move the cursor away, click outside, or press `Esc`**: hides DockDock back behind the native Dock. When DockDock is already hidden, scrolling down on the macOS Dock can hide open apps and Finder windows to reveal the Desktop. An optional second scroll opens a glass app picker, in focused-card or horizontal-bar style. The last hidden app is selected by default. Swipe left or right, use the arrow keys, or click an app to choose it. Swipe up to open it. Swipe down can also confirm, enabled by default and configurable in settings. The app selection swipe distance has its own setting. System Settings is included.
- **Native macOS feel**: authentic Clear Liquid Glass (`NSGlassEffectView` on macOS 26+ with adjustable transparency slider, layered frosted glass on macOS 14/15), selectable 120fps hover effects (macOS Dock Wave or Fixed Zoom), automatic icon sizing matched to your macOS Dock, running app dots, launch bounce, and floating tooltips.
- **Trackpad haptic feedback**: optional Force Touch haptic feedback (Light, Medium, Strong) on vertical and horizontal swipe gestures.
- **Apps and Folders (Stacks)**: drag and drop apps, folders, or files directly into any drawer, add apps from your macOS Dock via the context menu, reorder by dragging, drop files onto an app icon to open them with that app, drag out to remove, and click folders to browse them in a grid stack popover or open in Finder.
- **iCloud Drive sync**: automatically mirrors your drawers and settings in `iCloud Drive/DockDock/config.json` (with local backup in `Application Support`) so your setup stays in sync across Macs without requiring paid entitlements.
- **Lightweight and zero-polling at idle**: when hidden, only a passive scroll event listener is active (0.0% idle CPU, ~58 MB RAM). No system permissions required for standard always-visible Dock usage.
- **Bilingual UI (EN / FR)**: full English and French localization (`locales/en.json` and `locales/fr.json`) with automatic system language detection.

### Installation

1. Download the latest `.dmg` or `.zip` from [GitHub Releases](https://github.com/infinition/DockDock/releases) and move `DockDock.app` into `/Applications`.
2. Because this open-source build is ad-hoc signed without a paid Apple Developer ID, clear the macOS quarantine attribute once in Terminal:

```bash
xattr -cr /Applications/DockDock.app
```

3. Launch `DockDock.app`. A stacked-dock icon appears in your menu bar. Hover the bottom macOS Dock and scroll up to reveal DockDock.
4. Optional Accessibility permission: only needed if you use the second scroll-up gesture to fill/maximize the active window. After updating an ad-hoc signed build, if macOS stops honoring the Accessibility toggle, reset it once in Terminal and re-enable it in System Settings:

```bash
tccutil reset Accessibility com.infinition.DockDock
```

### Build from Source

Requirements: macOS 14+ and Swift 6+ (Xcode Command Line Tools).

```bash
git clone https://github.com/infinition/DockDock.git
cd DockDock
swift test
./scripts/build_app.sh --install
open /Applications/DockDock.app
```

Pass `--dmg` to also package a `.dmg`, `.zip`, and `checksums-sha256.txt` inside `dist/`.

### Architecture

```text
DockDock/
├── Sources/
│   ├── DockDockApp/           # NSApplication entry point (LSUIElement)
│   └── DockDockCore/
│       ├── Localization/      # JSON i18n loader (EN / FR)
│       ├── Models/            # DockItem, DockDrawer, DockSettings
│       ├── Storage/           # JSON config persistence & SMAppService
│       ├── Engine/            # GestureClassifier, ScrollGestureEngine,
│       │                      # MagnificationMath, NativeDockGeometry,
│       │                      # RunningAppsMonitor, IconCache, DockController
│       └── UI/                # DockPanel, DockContentView, FolderStackPanel,
│                              # MenuBarController, SettingsWindowController
├── Tests/DockDockTests/       # Parity, persistence, gesture & magnification tests
├── locales/                   # en.json, fr.json
└── scripts/                   # generate_icon.swift, build_app.sh
```

### Legal Notice

DockDock is an independent open-source project released under the MIT License. It is not affiliated with, endorsed by, or sponsored by Apple Inc. macOS and Finder are trademarks of Apple Inc.

---

<a id="francais"></a>

## Français

### Présentation

DockDock ajoute un dock secondaire masqué et multi-tiroirs juste au-dessus du Dock macOS. Vous gardez un Dock principal épuré tout en regroupant vos applications secondaires, dossiers de travail et fichiers dans plusieurs tiroirs accessibles sans quitter le bas de l'écran.

- **Scroll vers le haut sur le Dock macOS** : fait glisser DockDock depuis l'arrière du Dock natif. Scroller une seconde fois vers le haut quand DockDock est ouvert peut agrandir la fenêtre active (`Fn+Ctrl+F`), passer en plein écran natif (`Fn+F`) si elle est déjà agrandie, ou revenir en fenêtre agrandie (`Fn+Ctrl+F`) si elle est déjà en plein écran.
- **Swipe gauche ou droite sur DockDock** (2 doigts au trackpad ou `Maj` + molette à la souris) : bascule entre vos tiroirs avec une transition horizontale fluide.
- **Scroll vers le bas, sortie du curseur, clic extérieur ou `Échap`** : masque DockDock derrière le Dock natif. Quand DockDock est déjà masqué, scroller vers le bas sur le Dock macOS masque les apps ouvertes et fenêtres Finder pour afficher le Bureau. Un second scroll ouvre un sélecteur d'apps en verre, en mode app sélectionnée ou barre horizontale. La dernière app masquée est sélectionnée par défaut. Balayez à gauche ou à droite, utilisez les flèches du clavier ou cliquez sur une app pour la choisir. Le swipe vers le haut l’ouvre. Le swipe vers le bas peut aussi confirmer, activé par défaut et réglable dans les paramètres. La distance du swipe de sélection se règle séparément. Réglages Système est inclus.
- **Rendu natif macOS** : Clear Liquid Glass natif (`NSGlassEffectView` sur macOS 26+ avec curseur de transparence, verre dépoli multicouche sur macOS 14/15), deux effets de survol à 120 ips au choix (Vague macOS façon Dock officiel ou Zoom fixe), taille des icônes calée sur votre Dock macOS, points d'activité des apps ouvertes, rebond au lancement et infobulles flottantes.
- **Retour haptique trackpad** : retour Force Touch activable et réglable (Léger, Moyen, Fort) lors des swipes haut, bas, gauche et droite.
- **Apps et dossiers (Stacks)** : glisser-déposer d'apps, dossiers ou fichiers dans le tiroir actif, ajout en un clic depuis le Dock macOS via le menu contextuel, réorganisation par glisser-déposer, dépôt d'un fichier sur une app pour l'ouvrir avec, retrait en glissant hors du dock, et ouverture des dossiers en aperçu grille navigable ou dans le Finder.
- **Synchronisation iCloud Drive** : sauvegarde miroir automatique dans `iCloud Drive/DockDock/config.json` (avec copie locale dans `Application Support`) pour retrouver vos tiroirs et réglages sur tous vos Mac sans entitlement payant.
- **Sobre et sans polling au repos** : lorsque le tiroir est masqué, seul un moniteur passif d'événements de scroll reste actif (0.0 % CPU au repos, ~58 Mo RAM). Aucune permission système requise pour un Dock toujours visible.
- **Interface bilingue (FR / EN)** : traduction complète via `locales/fr.json` et `locales/en.json`, calée par défaut sur la langue de macOS.

### Installation

1. Téléchargez la dernière archive `.dmg` ou `.zip` depuis [GitHub Releases](https://github.com/infinition/DockDock/releases) et placez `DockDock.app` dans `/Applications`.
2. Ce build open source étant signé en ad-hoc sans compte Apple Developer payant, retirez l'attribut de quarantaine macOS une fois dans le Terminal :

```bash
xattr -cr /Applications/DockDock.app
```

3. Lancez `DockDock.app`. Une icône discrète apparaît dans la barre de menus. Survolez votre Dock macOS en bas de l'écran et scrollez vers le haut pour révéler DockDock.
4. Permission Accessibilité (optionnelle) : nécessaire uniquement pour le second scroll vers le haut qui agrandit la fenêtre active. Après une mise à jour d'un build signé en ad-hoc, si macOS ne réapplique pas la permission, réinitialisez-la une fois dans le Terminal puis réactivez-la dans Réglages Système :

```bash
tccutil reset Accessibility com.infinition.DockDock
```

### Compiler depuis les sources

Prérequis : macOS 14+ et Swift 6+ (Xcode Command Line Tools).

```bash
git clone https://github.com/infinition/DockDock.git
cd DockDock
swift test
./scripts/build_app.sh --install
open /Applications/DockDock.app
```

Ajoutez `--dmg` pour générer également le `.dmg`, le `.zip` et `checksums-sha256.txt` dans `dist/`.

### Mention légale

DockDock est un projet open source indépendant publié sous licence MIT. Il n'est ni affilié, ni approuvé, ni sponsorisé par Apple Inc. macOS et Finder sont des marques déposées d'Apple Inc.
