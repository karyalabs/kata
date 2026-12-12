# Kata identity

![Kata by Karya Labs. Composable interactions for Dart and Flutter.](social.png)

The **Unit** mark puts one point between two brackets. In the selection lab,
the brackets stay in place as the point appears and disappears. That small
change shows what Kata tracks while the app controls how it looks.

## Artwork

| Asset | On light | On dark | Use |
| --- | --- | --- | --- |
| Full logo | [Ink](unit-logo-ink.svg) | [White](unit-logo-white.svg) | Headers and introductions, 96 px wide or larger |
| Unit mark | [Ink](unit-sign-ink.svg) | [White](unit-sign-white.svg) | Favicons and compact spaces, 16 px or larger |
| Wordmark | [Ink](type-logo-ink.svg) | [White](type-logo-white.svg) | When the mark already appears nearby |

Write **Kata** in prose and use the lowercase artwork for the logo. Use the
outlined SVGs as supplied. Leave at least a quarter of the mark's height clear
on every side. Keep the proportions and spacing intact and the artwork
monochrome. Use the [1280 × 640 PNG](social.png) for link previews.

## Interface

Use a 4 px spacing unit. Set body text in Geist at 400 and display titles at
450 with −0.045 em tracking. The example bundles [Geist](https://github.com/google/fonts/tree/main/ofl/geist)
under the [SIL Open Font License](../../example/assets/OFL.txt).

| Role | Light | Dark |
| --- | --- | --- |
| Paper | `#FAFAF9` | `#171717` |
| Ink | `#171717` | `#FAFAF9` |
| Rules | `#DDDDDA` | `#373737` |
| Secondary text | `#626260` | `#B2B2B0` |
| Interaction | `#125BDF` | `#86B2FF` |

Reserve blue for interaction. Pair it with a focus outline or a visible dot
and selection label so the state remains clear without color.

The [tokens](tokens.json) describe Kata's own surfaces. The
[example](../../example/lib/identity.dart) implements them locally.
Applications using the SDK supply their own visual language.
