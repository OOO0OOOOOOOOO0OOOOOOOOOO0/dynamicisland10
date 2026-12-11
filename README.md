# Dynamic Island 10

Une Dynamic Island animée pour les iPhone 64 bits sous **iOS 10** (jailbreak + Cydia Substrate).

**Site et démo interactive :** https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/

**Source Cydia :** `https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/`

> Astuce : l'adresse mélange des « o » et des zéros. Ouvrez le site dans Safari sur l'iPhone et utilisez le bouton « Ajouter à Cydia » ou « Copier » plutôt que de la taper.


**iOS 26 Pack** : tous les tweaks en une seule installation. Ajoutez la source https://ooo0ooooooooo0oooooooooo0.github.io/dynamicisland10/ dans Cydia et installez « iOS 26 Pack ». Les .deb sont aussi joints aux [releases](https://github.com/OOO0OOOOOOOOO0OOOOOOOOOO0/dynamicisland10/releases).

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

## Autres tweaks de la source

| Paquet | Dossier | Ce qu'il fait |
| --- | --- | --- |
| Volume Pill (iOS 10) | `VolumePill/` | Remplace le carré de volume par une fine pilule en verre près des boutons (style iOS 17). Toucher pour l'élargir, glisser pour régler. |
| Lock Screen Moderne (iOS 10) | `ModernLock/` | Grande horloge épaisse avec la date au-dessus, notifications empilées en bas de l'écran verrouillé. |
| Glass Dock & Folders (iOS 10) | `GlassDock/` | Dock flottant arrondi en verre sans libellés, dossiers en verre dépoli. |
| Home Bar (iOS 10) | `HomeBar/` | La barre de l'iPhone X : glisser = accueil, glisser et maintenir = multitâche, glisser sur le côté = changer d'app. Dans les apps, sur l'accueil et sur l'écran verrouillé. Dépend de Gestes modernes (Centre de contrôle en haut à droite). |
| Batterie % (iOS 10) | `BatteryPercent/` | Le pourcentage dans l'icône de batterie (vert en charge, jaune en économie d'énergie, rouge ≤ 20 %). |
| Gestes modernes (iOS 10) | `ModernGestures/` | 2.0 : en haut à droite, un vrai Centre de contrôle façon iOS récents (connexions, musique, luminosité, volume, rotation, économie d'énergie, Ne pas déranger, Night Shift, lampe, raccourcis) ; en haut à gauche, le vrai écran verrouillé (heure, notifications) ; au milieu, le Centre de notifications habituel. |

Volume Pill, Lock Screen Moderne et Glass Dock & Folders sont testés sur iPhone 5s (iOS 10.3.1). Gestes modernes aussi. Home Bar et Batterie % sont nouveaux. Installez les tweaks un par un. En cas de problème, maintenez « volume + » pendant le respring (mode sans échec de Substrate) puis supprimez le paquet.

## Compiler

Prérequis : [Theos](https://theos.dev), le SDK `iPhoneOS10.3.sdk` dans `$THEOS/sdks`, et `ldid`.

```bash
THEOS=~/theos tools/build-repo.sh
```

Le script compile tous les tweaks (la racine + chaque dossier qui contient un `control`), fabrique les `.deb` dans `docs/debs/` et régénère l'index Cydia (`Packages`, `Packages.gz`, `Packages.bz2`). Il suffit ensuite de pousser sur `main` : GitHub Pages sert le dossier `docs/`.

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
