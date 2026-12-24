readsb for RealTraffic, Windows (64 bit), version @VERSION@
===========================================================

Receive aircraft with an RTL-SDR dongle and feed them to RealTraffic.
For Windows 10 and 11. Extract the whole zip file into a folder first, the
scripts do not work from inside the zip.

Three steps
-----------

1. Install the driver. Plug in the RTL-SDR dongle with a 1090 MHz antenna,
   download Zadig from https://zadig.akeo.ie and start it. In the menu choose
   Options, List All Devices. Select "Bulk-In, Interface (Interface 0)" in the
   list, make sure WinUSB is selected as the new driver and press the button
   (Install Driver or Replace Driver). This is needed once per dongle and USB
   port. Be careful to select the dongle and not another device.

2. Double-click "Start feeding RealTraffic.bat". These programs are not signed,
   so Windows may show "Windows protected your PC": click "More info", then
   "Run anyway".

3. The first time, the script asks for your feeder UUID. You find it here:
   https://www.flyrealtraffic.com/account/feeder

Leave the window open while you feed. Ctrl-C in that window stops the feed.

What is in this folder
----------------------

Start feeding RealTraffic.bat   starts the receiver and the feed
View traffic (viewadsb).bat     list of the aircraft you receive, while the feed
                                is running. Press f for the status of the feed,
                                Ctrl-C to end.
realtraffic_uuid.txt            your UUID, created by the first start.
                                Delete it to enter another one.
bin, usr                        the programs and the files they need
licenses                        licence texts

Help
----

"no supported devices found": the dongle is not plugged in, or the WinUSB driver
is missing (step 1).
"error opening the RTLSDR device": the driver is missing, or another program is
using the dongle.
The Ping column of the feed status stays empty: Windows only allows it to
programs started as administrator. The feed itself is not affected.

More instructions: https://www.flyrealtraffic.com/feeders/

Licences and source code
------------------------

readsb is free software under the GNU General Public License, version 3 or
later, and comes without any warranty. Source code of this build:
https://github.com/nebukadnezar/readsb (commit @COMMIT@)

librtlsdr (GNU General Public License, version 2 or later) is part of the
programs: https://github.com/rtlsdrblog/rtl-sdr-blog (commit @RTLSDR_COMMIT@)

The DLL files in the bin folder and the terminal descriptions in the usr folder
are unchanged files of these Cygwin packages:
@PACKAGES@
Their source code is available from https://cygwin.com/packages/ and the Cygwin
mirrors, their licence texts are in the licenses folder.
