readsb for RealTraffic, macOS (@ARCH@), version @VERSION@
=========================================================

Receive aircraft with an RTL-SDR dongle and feed them to RealTraffic.
Needs macOS @MINOS@ or newer on @CPU@.

Three steps
-----------

1. Plug in the RTL-SDR dongle with a 1090 MHz antenna. No driver is needed.

2. Allow the download. These programs are not signed with an Apple developer
   certificate, so macOS blocks them at first. Open Terminal, type

       xattr -dr com.apple.quarantine 

   with a space at the end, drag this folder onto the Terminal window and
   press Enter. That is needed once per download.

   On macOS versions before 15 you can instead right-click (or Ctrl-click) the
   start script and choose Open, then Open again.

3. Double-click "Start feeding RealTraffic.command". The first time, it asks
   for your feeder UUID. You find it here:
   https://www.flyrealtraffic.com/account/feeder

Leave the window open while you feed. Ctrl-C in that window stops the feed.

What is in this folder
----------------------

Start feeding RealTraffic.command   starts the receiver and the feed
View traffic (viewadsb).command     list of the aircraft you receive, while the
                                    feed is running. Press f for the status of
                                    the feed, Ctrl-C to end.
realtraffic_uuid.txt                your UUID, created by the first start.
                                    Delete it to enter another one.
readsb, viewadsb, lib               the programs and the libraries they use
licenses                            licence texts

Help
----

"no supported devices found": the dongle is not plugged in, or not recognised.
"error opening the RTLSDR device": another program is using the dongle.

More instructions: https://www.flyrealtraffic.com/feeders/

Licences and source code
------------------------

readsb is free software under the GNU General Public License, version 3 or
later, and comes without any warranty. Source code of this build:
https://github.com/nebukadnezar/readsb (commit @COMMIT@)

Libraries included, taken from Homebrew (https://brew.sh):
@LIBRARIES@
Their licence texts are in the licenses folder, their source code is linked
from https://formulae.brew.sh/formula/<name>
