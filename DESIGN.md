---
name: "Global Mangrove Watch Field"
description: "High-contrast, sunlight-readable Material 3 mobile design system for field conservationists monitoring mangrove extent, alerts, and offline regions."
---

## Overview

Global Mangrove Watch Field is a rugged, sunlight-readable Material 3 mobile interface designed for coastal researchers, rangers, and conservationists working outdoors in bright tropical conditions. The aesthetic pairs crisp white floating surfaces over deep satellite imagery with a high-contrast mangrove teal primary palette, generous 48dp+ one-handed touch targets, and unmistakable semantic alert hues.

## Colors

The palette follows the Global Mangrove Watch brand guidelines: deep mangrove teal (`#006A65` / `#00857F`) for primary actions and 30m mangrove habitat extent (matching the permanent mangrove class in change animations), bright mangrove teal (`#00C5BD`) for the 10m Mangrove Extent 2020 baseline, warm sand (`#C8A96A`) for tidal marshes, and secondary brand hues—ocean blue (`#12689B`), mangrove green (`#679C42`), lime (`#D6E029`), and coastal slate (`#728B92`)—plus warm yellow-to-magenta alert hues (`alert-yellow` through `alert-magenta`) for deforestation disturbance signals. Pure white (`surface-container-lowest`) and deep charcoal neutrals (`#151C23`) ensure maximum legibility under direct sunlight.

- **Primary & Primary Container:** Deep mangrove teal (`#006A65` / `#00857F`) for primary buttons, active switches, and brand headers.
- **Map & Alert Accents:** Mode-agnostic semantic hues for mangrove extent (`mangrove-extent`), mangrove gain (`mangrove-gain`), secondary brand accents (`brand-ocean`, `brand-lime`, `brand-slate`), deforestation alerts (`alert-yellow`, `alert-amber`, `alert-orange`, `alert-red`, `alert-magenta`), and offline readiness (`status-offline`, `status-offline-bg`).
- **Surfaces:** Pure white (`surface-container-lowest`) for floating map controls and bottom sheets, with cool slate tints for grouped cards and sliders.

```yaml
colors:
  mangrove-extent: "#006A65"
  mangrove-extent-2020: "#00C5BD"
  mangrove-gain: "#679C42"
  tidal-marsh: "#C8A96A"
  brand-ocean: "#12689B"
  brand-lime: "#D6E029"
  brand-slate: "#728B92"
  alert-yellow: "#F5C400"
  alert-amber: "#D97706"
  alert-orange: "#EA580C"
  alert-red: "#DC2626"
  alert-magenta: "#A21CAF"
  status-offline: "#006A65"
  status-offline-bg: "#E0F7F5"
  light:
    primary: "#006A65"
    on-primary: "#FFFFFF"
    primary-container: "#00857F"
    on-primary-container: "#FFFFFF"
    secondary: "#12689B"
    on-secondary: "#FFFFFF"
    secondary-container: "#D2F4F1"
    on-secondary-container: "#003734"
    tertiary: "#9600AC"
    on-tertiary: "#FFFFFF"
    tertiary-container: "#FFF0FA"
    on-tertiary-container: "#580065"
    error: "#BA1A1A"
    on-error: "#FFFFFF"
    error-container: "#FFDAD6"
    on-error-container: "#93000A"
    background: "#F7F9FF"
    on-background: "#151C23"
    surface: "#F7F9FF"
    surface-dim: "#D4DBE4"
    surface-bright: "#FFFFFF"
    surface-container-lowest: "#FFFFFF"
    surface-container-low: "#EDF4F3"
    surface-container: "#E4EEED"
    surface-container-high: "#DCE7E6"
    surface-container-highest: "#D1DFDD"
    on-surface: "#151C23"
    surface-variant: "#D9E5E3"
    on-surface-variant: "#3E4948"
    outline: "#728B92"
    outline-variant: "#BDC9C7"
    inverse-surface: "#2A3138"
    inverse-on-surface: "#EBF1FB"
    inverse-primary: "#78D6CF"
    shadow: "#000000"
    scrim: "#000000"
  dark:
    primary: "#78D6CF"
    on-primary: "#003734"
    primary-container: "#00857F"
    on-primary-container: "#050606"
    secondary: "#44E1D9"
    on-secondary: "#003734"
    secondary-container: "#00C5BD"
    on-secondary-container: "#00201E"
    tertiary: "#FBABFF"
    on-tertiary: "#580065"
    tertiary-container: "#B91FD1"
    on-tertiary-container: "#FFF0FA"
    error: "#FFB4AB"
    on-error: "#690005"
    error-container: "#93000A"
    on-error-container: "#FFDAD6"
    background: "#0D141B"
    on-background: "#DCE3ED"
    surface: "#0D141B"
    surface-dim: "#0D141B"
    surface-bright: "#333A41"
    surface-container-lowest: "#080F15"
    surface-container-low: "#151C23"
    surface-container: "#192027"
    surface-container-high: "#242B32"
    surface-container-highest: "#2E353D"
    on-surface: "#DCE3ED"
    surface-variant: "#3E4948"
    on-surface-variant: "#BDC9C7"
    outline: "#879391"
    outline-variant: "#3E4948"
    inverse-surface: "#DCE3ED"
    inverse-on-surface: "#2A3138"
    inverse-primary: "#006A65"
    shadow: "#000000"
    scrim: "#000000"
```

## Typography

Following the Global Mangrove Watch brand guidelines, **Open Sans** is used across all display, headline, and body roles—pairing **Open Sans Bold** (`700`) for clear field headings and metrics with **Open Sans Light** (`300`) and Regular (`400`) for legible labels and descriptions—while **Space Mono** renders coordinates, hectare counts, and storage sizes with tabular precision.

```yaml
typography:
  display-md:
    fontFamily: "Open Sans"
    fontSize: 36px
    fontWeight: 300
    lineHeight: 42px
    letterSpacing: -0.5px
  display-md-mobile:
    fontFamily: "Open Sans"
    fontSize: 28px
    fontWeight: 300
    lineHeight: 34px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Open Sans"
    fontSize: 24px
    fontWeight: 700
    lineHeight: 30px
    letterSpacing: -0.2px
  headline-md:
    fontFamily: "Open Sans"
    fontSize: 20px
    fontWeight: 700
    lineHeight: 26px
    letterSpacing: 0px
  title-lg:
    fontFamily: "Open Sans"
    fontSize: 18px
    fontWeight: 700
    lineHeight: 24px
    letterSpacing: 0px
  title-md:
    fontFamily: "Open Sans"
    fontSize: 16px
    fontWeight: 700
    lineHeight: 22px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Open Sans"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Open Sans"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Open Sans"
    fontSize: 14px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Open Sans"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 16px
    letterSpacing: 0.2px
  label-sm:
    fontFamily: "Open Sans"
    fontSize: 11px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.25px
  mono-md:
    fontFamily: "Space Mono"
    fontSize: 13px
    fontWeight: 400
    lineHeight: 18px
    letterSpacing: 0px
```

## Layout & Spacing

Mobile-first single-column layout (`390px` viewport) built on a strict `4px`/`8px` spatial grid. Primary controls and bottom sheets sit within the lower thumb zone for effortless one-handed field operation, with all interactive controls maintaining a minimum `48px` (`48dp`) touch target height and width.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  touch-target: 48px
  sheet-padding: 20px
  page-margin: 16px
```

## Elevation & Depth

Surfaces float cleanly above the full-bleed satellite map using crisp tonal contrast (`#FFFFFF` over dark imagery) paired with soft, grounded ambient shadows (`0 4px 16px rgba(15, 23, 42, 0.18)`) and subtle `1px` `outline-variant` borders on grouped cards. No glassmorphism or heavy blur is used, preserving sharp sunlight legibility.

## Shapes

Material 3 rounded geometry: `24px` (`xl`) top corners on bottom sheets, `16px` (`lg`) on floating map bars and region cards, `12px` (`md`) on segmented basemap selectors and FABs, and `9999px` (`full`) on status pills, drag handles, and switches.

```yaml
rounded:
  sm: 8px
  DEFAULT: 12px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Motion is crisp and immediate so field interactions register clearly without delay. Switches and FAB presses respond within `100ms`, while bottom sheets glide smoothly into view over `250ms` with standard Material 3 decelerated easing.

```yaml
motion:
  state-change:
    duration: 100ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 250ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 150ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

Copy is direct, scientific, and field-ready. Labels use concise sentence case ("Offline Ready", "Available Offline", "Recent Satellite Imagery"), metrics pair exact values with units (`14,280 ha`, `142 MB`), and destructive actions are clearly labeled ("Remove").

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Slider** → `@components/slider.html` — `slider-continuous`, `slider-discrete`, `slider-range`
- **Toggle** → `@components/toggle.html` — `toggle-standard`, `toggle-label`, `toggle-description`
