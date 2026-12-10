# Dynamic Island 10

Une Dynamic Island animée pour les iPhone 64 bits sous **iOS 10** (jailbreak + Cydia Substrate).

**Site et démo interactive :** https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/

**Source Cydia :** `https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/`

## Fonctions

- **Chronomètre en direct** : lancé dans l'app Horloge, le temps défile dans l'île, partout (même sur l'écran verrouillé). Pause et remise à zéro sont détectées.
- **Lecteur universel** via MediaRemote (Musique, Spotify, YouTube…) : pochette, ondes sonores à la couleur de l'album, lecteur agrandi avec précédent / pause / suivant.
- **Île divisée** quand le chrono et la musique tournent en même temps.
- **Bannières** : charge (vert, avec %), batterie faible (rouge, 20 %), mode silencieux / sonnerie, déverrouillage avec cadenas animé.
- **Toucher** l'île pour l'agrandir (date et batterie, chrono géant, lecteur), **maintenir** pour basculer entre **noir** (par défaut) et **verre dépoli**.
- Animations à ressort, coins qui se déforment en douceur, icônes vectorielles dessinées en code.

## Installation

1. Dans Cydia : **Sources → Modifier → Ajouter**, puis `https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/`
2. Installez **Dynamic Island (iOS 10)**, puis faites un respring.

Compatibilité : iOS 10.0 → 10.3.3, arm64 (iPhone 5s, 6, 6s, SE, 7). Testé sur iPhone 5s, iOS 10.3.1, doubleH3lix.

## Compiler

Prérequis : [Theos](https://theos.dev), le SDK `iPhoneOS10.3.sdk` dans `$THEOS/sdks`, et `ldid`.

```bash
THEOS=~/theos tools/build-repo.sh
```

Le script compile le tweak, fabrique le `.deb` dans `docs/debs/` et régénère l'index Cydia (`Packages`, `Packages.gz`, `Packages.bz2`). Il suffit ensuite de pousser sur `main` : GitHub Pages sert le dossier `docs/`.

### Pièges d'une toolchain récente avec iOS 10

| Problème | Solution |
| --- | --- |
| Le dylib ne se charge pas : `objc_alloc` / `objc_opt_*` n'existent qu'à partir d'iOS 13 | `-fobjc-runtime=ios-10.0 -fno-objc-convert-messages-to-runtime-calls -fno-objc-msgsend-selector-stubs` |
| Le lien échoue (« built for iOS Simulator ») avec le SDK 10.3 | `-Wl,-ld_classic` |
| Cydia télécharge le paquet mais ne l'installe pas | le `tar` de macOS ajoute des en-têtes pax / xattr que le vieux dpkg refuse : archives `--format ustar --no-xattrs`, propriétaire root:wheel |
| Signature | `ldid -Hsha1 -Hsha256 -S` |

## Structure

```
Tweak.x                 le tweak (SpringBoard + app Horloge)
DynamicIsland10.plist   filtre Substrate (SpringBoard, Horloge)
control                 métadonnées du paquet
tools/build-repo.sh     compilation + paquet + index Cydia
docs/                   site GitHub Pages + dépôt Cydia
```

## Licence

MIT, voir [LICENSE](LICENSE).

Projet indépendant, non affilié à Apple Inc. iPhone, iOS et Dynamic Island sont des marques d'Apple Inc. Aucune ressource graphique d'Apple n'est incluse : les icônes sont dessinées en code.
