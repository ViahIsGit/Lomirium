# Ember for Lomiri

This QML adaptation uses the EmberLauncher attachment's colored drawers,
Bricolage Grotesque typography, clock blocks and outlined cards. The native
Lomiri application model supplies installed applications and launches them
through the existing shell signal. Search covers all drawers. The date
switches between the clock and application pages.

The rootfs builder installs the adapter through `install.py`. Installation
checks the supported UBports drawer digest and retains the original for
`--restore`. A package update that changes that drawer requires reviewing
the adapter before building another image.

Qt 5's `qmltestrunner -input tests/tooling/rootfs/ember` exercises search,
categories, app activation and model updates. The host-side tests use fixture
apps. The ARM64 build also runs `smoke_test.py --root <rootfs>` with the actual
installed Lomiri modules and a private D-Bus session. It requires the drawer
to load, enumerate applications and emit the selected native application id.
Physical-device validation remains required for the complete shell.

Android widgets, Android icon-pack APIs and the Groq organizer require their
own Ubuntu implementations. The existing Lomiri status panel and running-app
management belong to the shell. The adaptation currently changes the drawer.

The supplied Ember project identifies DKLabs as its author. This adaptation
uses the supplied visual design with new GPL-2.0-or-later QML. The Lomiri
adapter retains the original GPL-3.0-or-later notice. Bricolage Grotesque
retains its SIL OFL notice. The included generic Arcticons icons retain
CC BY-SA 4.0 attribution under `ui/icons/LICENSE.txt`; their stroke is
recolored for the Ember cards.
