# MonkeRig-GodotGorillaLocomotion-Port

![The monke on the spawn floor](docs/screenshot.png)

A starter project for making your own gorilla-movement VR monke game in **Godot 4.7**.
You get the monke, the arm-swinging movement and a small test map. Everything else is yours to build.

## Open it

1. Download [Godot 4.7.x](https://godotengine.org/download) (the standard version, not .NET).
2. Download this project: **Code > Download ZIP** on GitHub and unzip it, or clone it:

   ```
   git clone https://github.com/tehrealaju-svg/MonkeRig-GodotGorillaLocomotion-Port.git
   ```

3. Start Godot, click **Import**, pick the `project.godot` file, then **Import & Edit**.
4. Press **F5** to play.

## Play on PC VR (PCVR)

1. Connect your headset to the PC: Quest Link / Air Link, or SteamVR.
2. Make that app the **active OpenXR runtime** (in the Meta Quest Link app or SteamVR settings).
3. Press **F5** in Godot. Put the headset on and push yourself around with your hands.

Right stick turns. Click the left stick to make your arms longer.

## Play without a headset

If no headset is connected, the game runs in a window. To force this even with a headset plugged in,
run Godot with `--xr-mode off` (or add it under **Debug > Customize Run Instances**).

| Key | Does |
|---|---|
| Click | grab the mouse (Esc lets go) |
| Mouse | look |
| W / S | arm-walk forward / back |
| Space | hop |
| L | longer arms |
| R | respawn |

This is only for testing your map. Climbing needs real hands.

## Put it on a Quest (standalone APK)

One-time setup:

1. **Export templates:** in Godot, **Editor > Manage Export Templates > Download and Install**.
2. **Android tools:** install [Android Studio](https://developer.android.com/studio) (for the Android SDK)
   and **JDK 17**. In **Editor > Editor Settings > Export > Android**, set *Android SDK Path* and *Java SDK Path*.
   Godot's full guide: [Exporting for Android](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html).
3. **Android build template:** **Project > Install Android Build Template**.
4. **OpenXR vendors plugin:** open the **AssetLib** tab, search **Godot OpenXR Vendors**, download and install it
   (it lands in `addons/godotopenxrvendors/`), then restart Godot. Banana Quest uses version 5.1.0.
5. **Headset:** turn on [Developer Mode](https://developer.oculus.com/documentation/native/android/mobile-device-setup/),
   plug the Quest into the PC with USB and accept *Allow USB debugging* inside the headset.

Then:

1. **Project > Export**, select the **Quest** preset (it is already set up).
2. Change **Package > Unique Name** from `com.example.monkegame` to your own, and change the name too.
3. Click **Export Project**, keep *Export With Debug* ticked, and save the `.apk`.
4. Install it with [SideQuest](https://sidequestvr.com/) or `adb install monkegame.apk`.
   It shows up in the headset's app library under *Unknown Sources*.

A release build for a store needs your own signing key. **Never upload your keystore or its password to GitHub.**

## What's in here

| File | What it is |
|---|---|
| `main.tscn` | the test map. Open it and move things around |
| `player/monke_player.tscn` | the whole player. Drop it into any scene of yours |
| `player/gorilla_locomotion.gd` | the movement maths |
| `player/monke_player.gd` | the VR rig, collisions and turning |
| `player/monke_avatar.gd` | the monke body: arms, fingers, head |
| `player/desktop_controls.gd` | keyboard test controls |
| `assets/models/` | the monke model and texture |

**Making a map:** anything you want to touch needs a `StaticBody3D` with a `CollisionShape3D`, on physics layer 1
(the default). A mesh on its own is just a picture. Copy one of the boxes in `main.tscn` to start.

**Ice:** add metadata `surface` = `ice` (a String) to a `StaticBody3D`.
**Slippery walls:** add metadata `slip` (a float, 1.0 = very slippery).

## Tweak the movement

Open `player/monke_player.tscn`, click **MonkePlayer**, and change the values in the Inspector.

| Value | Default | Effect |
|---|---|---|
| Jump Multiplier | 1.2 | bigger = stronger flings |
| Max Jump Speed | 6.5 | the speed cap for a fling (m/s) |
| Velocity Limit | 0.4 | pushes slower than this do not fling |
| Max Arm Length | 1.5 | how far a hand can reach from your head (m) |
| Arm Length | 1.0 | reach multiplier |
| Slide Factor | 0.03 | how much planted hands slide |
| Gravity | 9.81 | lower = floatier |
| Body Friction | 0.6 | how fast you stop sliding on the ground |
| Turn Mode | SNAP | SNAP, SMOOTH or NONE |

Fur colour: click **MonkeAvatar** and change **Fur Color**.

## Credits

Monke model + locomotion from **Banana Quest** by Ambrose.

The locomotion is a GDScript port of [GorillaLocomotion](https://github.com/Another-Axiom/GorillaLocomotion)
by **Another Axiom** (MIT licence, included in [LICENSE](LICENSE)). This project is not affiliated with
Another Axiom or Gorilla Tag.

## Licence

- **Code:** MIT, see [LICENSE](LICENSE).
- **Monke model and textures:** [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), see
  [LICENSE-MODEL.md](assets/models/LICENSE-MODEL.md). You can use and change them, also in games you sell,
  as long as you credit: **"Monke model by Ambrose, Banana Quest"** and say if you changed them.
