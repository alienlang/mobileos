# Open Flood emulator evidence

This file records enough of the Android run for somebody else to reproduce
it, and it doesn't ask the reader to trust the GIF alone. The current APK was
installed again after the end-of-game guard landed. All nine screenshots came
out byte-identical to the first capture, which makes sense because the guard
can't affect the first eight moves, and the hashes below are from that second
run with the current bytes.

## Builds and tools

- APK: 16,885 bytes, SHA-256
  `7bea4c95b12b1b8a4fb28b625b7e90faff519bdaaa96017b4e56195eb5385522`.
  Its `classes.dex` hashes to
  `091312e83f3c682fea0d90cf900a6d4814bd68eff8db252afc7dd9fa04cb77de`, and
  the signer pin is
  `f625dcade16d19c834fa8cb62baf3a528a5ea481b33d5eb01f62ec09cdddb445`.
- Android platform tools came from Android SDK Platform 11 revision 3.
  `aapt2` was 2.19-6966805, `javac` was 1.8.0_514 with source and target 8,
  D8 was 2.1.7-r1, and `apksigner` was 0.9. The build ran `aapt2 compile`,
  `aapt2 link`, `javac`, `d8 --min-api 21`, `zipalign -f 4`, and
  `apksigner sign`, in that order. There was no Gradle, R8, or desugaring.
- Emulator: Android Emulator 37.4.5.0, build 17302827, from
  `emulator-linux_x64-17302827.zip`, SHA-256
  `8dc2bcac4b39dc9b20b6245e0e427975fc33b6053580d7752c1353fa90c73d23`.
- System image: API 30 default x86_64 revision 10, from
  `x86_64-30_r11.zip`, SHA-256
  `8d591034a4244a920d7a3ec274bb1734dd6474a3d8c11d0fce902010db3a13aa`.
  The guest reported `sdk_phone_x86_64-userdebug 11 RSR1.210722.013.A2
  10067904`, security patch 2021-08-05, and kernel
  `5.4.86-android11-2-00006-gae78026f427c-ab7595864`.
- Host capture tools were adb 33.0.2-8557947 and ffmpeg 8.0.3. The AVD used
  KVM, four CPUs, 2048 MiB, SwiftShader, 720 x 1280 at 320 dpi, portrait,
  `Etc/UTC`, no snapshot, no window, and no audio. Animation scales and
  automatic time were all off.

## Holding the clock

Setting the guest clock once wasn't precise enough, because process start put
the seed hundreds of milliseconds after the target second. Three guest loops
therefore kept setting the wall clock to the same whole second while the app
launched. The image is a userdebug build, but adbd doesn't start as root, so
`adb root` comes first and the clock command waits for adbd to come back:

```sh
adb -s emulator-5554 root
adb -s emulator-5554 wait-for-device
adb -s emulator-5554 shell "
  date -u @1767225600 >/dev/null
  n=0; pids=
  while [ \$n -lt 3 ]; do sh -c 'while :; do date -u @1767225600 >/dev/null; done' >/dev/null 2>&1 & pids=\"\$pids \$!\"; n=\$((n+1)); done
  sleep 1
  am start -W -n com.gunshippenguin.openflood/.GameActivity >/dev/null
  kill \$pids 2>/dev/null; wait 2>/dev/null; true
"
```

Monotonic time kept running normally, so Android's own timeouts didn't care.
Each attempt then had to prove itself. The capture script read all 324 cell
centers from the screenshot, matched them against Java's `Random` sequence in
a two-second window, and retried unless the only matching seed was exactly
`1767225600000`. The current run landed it on the first attempt.

The moves were colors `0 1 4 0 1 2 4 3`, tapped at `x=60+120*c, y=966` with
one screenshot after each. A UI dump after move eight showed `8 / 31`, and the
flooded region counted 1, 2, 3, 5, 7, 9, 13, 17, then 23 cells.

## Screenshot hashes

- `01-launch.png`: `aa23a4d5ea1dfc135650b26e19583c253d2431e2531fdda9823e32cf364af0fd`
- `02-move1-color0.png`: `4d2e744413c91dccaa1bd4d5ac3f7fe8b8ee877aa3d4d9790c055ca8357d28c8`
- `03-move2-color1.png`: `aae20529719ea451c79abf7411a65f8934db73a93dd5831f5bde3d76d52506e6`
- `04-move3-color4.png`: `f873126d47bca6b08072a18b266f42c312c0e42b83244907846ee4a92f021ab9`
- `05-move4-color0.png`: `3f704173cdc048904d5e29eec2b3443fa8d9ea4c80370c06d5073c7395fcfc2e`
- `06-move5-color1.png`: `88d689002863917770d8159ad39e6ca429a580744cfb7d1c8fd7158e35f26354`
- `07-move6-color2.png`: `9d9ba2434c59448683f9837266e53d341af0949b6be830cbfdceb20cf0e374ed`
- `08-move7-color4.png`: `f4cd4aa58c1473c7689b7a007862fb49db3c9831697913ce6c5b7ba27cee225d`
- `09-move8-color3.png`: `0e8d75335422c7498c4685adaab3244b7284a188f83cc71225087f54b570f404`

The README GIF scales each emulator screenshot to 360 x 640 with nearest
neighbor, crops the 360 x 640 game from the 360 x 800 Wasm frame at y=80,
places them side by side, and holds each move for 0.7 seconds. The finished
`docs/assets/mobileos-open-flood.gif` is 36,883 bytes, SHA-256
`3a3d5f2023e5a27cc605955c3b71060a56696450ca7b72e573757062a22119dc`.

## Adapted activity

`GameSettings.java` stayed unchanged. `Game.java` lost one Java `assert`, and
`FloodView.java` passes a reusable `Rect` to `drawRect`; the upstream commit
in `docs/android-apk-transpilation.md` gives those files. The activity below
is the substantial adaptation, so it's recorded in full. Its `finished` flag
is what honors upstream's non-cancelable end-of-game dialog: once the status
line says "Excellent" or "Game Over", color taps do nothing until New Game.

```java
package com.gunshippenguin.openflood;

import android.app.Activity;
import android.os.Bundle;
import android.graphics.Paint;
import android.view.View;
import android.widget.Button;
import android.widget.TextView;

/**
 * Activity allowing the user to play the actual game.
 */
public class GameActivity extends Activity {
    private Game game;
    private GameSettings gameSettings;

    private FloodView floodView;
    private TextView stepsTextView;
    private TextView statusTextView;

    private int lastColor;
    private int finished;

    // Colors to be used for the board
    private int[] colors = {
            0xFF813237, // Hamber Maroon
            0xFF8296FF, // Hamber Blue
            0xFFFFD700, // PW Gold
            0xFF000000, // PW Black
            0xFF1B13C8, // Madrona Blue
            0xFF008834, // Madrona Green
            0xFFCC5200, // Orange
            0xFFFF00FF, // Magenta
    };
    private Paint paints[];

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_game);

        // The defaults SettingsActivity chose: boardSizeChoices[3] and
        // numColorsChoices[3].
        gameSettings = new GameSettings(18, 6);

        // Get the FloodView
        floodView = (FloodView) findViewById(R.id.floodView);

        // Initialize the paints array and pass it to the FloodView
        initPaints();
        floodView.setPaints(paints);

        Button newGameButton = (Button) findViewById(R.id.newGameButton);
        newGameButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                newGame();
            }
        });

        // Get the steps text view
        stepsTextView = (TextView) findViewById(R.id.stepsTextView);
        statusTextView = (TextView) findViewById(R.id.statusTextView);

        int[] buttonIds = {
                R.id.color0, R.id.color1, R.id.color2,
                R.id.color3, R.id.color4, R.id.color5
        };
        for (int i = 0; i < gameSettings.getNumColors(); i++) {
            final int localI = i;
            Button newButton = (Button) findViewById(buttonIds[i]);
            newButton.setOnClickListener(new View.OnClickListener() {
                @Override
                public void onClick(View v) {
                    if (finished == 0 && localI != lastColor) {
                        doColor(localI);
                    }
                }
            });
            newButton.setBackgroundColor(colors[i]);
        }

        // Set up a new game
        newGame();
    }

    private void initPaints() {
        paints = new Paint[colors.length];
        for (int i = 0; i < colors.length; i++) {
            paints[i] = new Paint();
            paints[i].setColor(colors[i]);
        }
        return;
    }

    private void newGame() {
        game = new Game(gameSettings.getBoardSize(), gameSettings.getNumColors());
        lastColor = game.getColor(0, 0);
        finished = 0;
        statusTextView.setText("");
        stepsTextView.setText(game.getSteps() + " / " + game.getMaxSteps());
        floodView.setBoardSize(gameSettings.getBoardSize());
        floodView.drawGame(game);
    }

    private void doColor(int color) {
        game.flood(color);
        floodView.drawGame(game);
        lastColor = color;
        stepsTextView.setText(game.getSteps() + " / " + game.getMaxSteps());

        if (game.checkWin()) {
            finished = 1;
            showWinDialog();
        } else if (game.getSteps() == game.getMaxSteps()) {
            finished = 1;
            showLoseDialog();
        }
        return;
    }

    public void showLoseDialog() {
        statusTextView.setText(R.string.lose_game_title);
    }

    private void showWinDialog() {
        statusTextView.setText(R.string.win_game_title);
    }
}
```

## Adapted layout, manifest, and strings

```xml
<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:orientation="vertical"
    android:layout_width="match_parent"
    android:layout_height="match_parent">
    <TextView android:id="@+id/stepsTextView"
        android:layout_width="match_parent" android:layout_height="wrap_content" />
    <com.gunshippenguin.openflood.FloodView android:id="@+id/floodView"
        android:layout_width="match_parent" android:layout_height="wrap_content" />
    <LinearLayout android:orientation="horizontal"
        android:layout_width="match_parent" android:layout_height="wrap_content">
        <Button android:id="@+id/color0" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
        <Button android:id="@+id/color1" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
        <Button android:id="@+id/color2" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
        <Button android:id="@+id/color3" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
        <Button android:id="@+id/color4" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
        <Button android:id="@+id/color5" android:layout_width="0dp" android:layout_weight="1" android:layout_height="wrap_content" />
    </LinearLayout>
    <TextView android:id="@+id/statusTextView"
        android:layout_width="match_parent" android:layout_height="wrap_content" />
    <Button android:id="@+id/newGameButton" android:text="@string/new_game"
        android:layout_width="match_parent" android:layout_height="wrap_content" />
</LinearLayout>
```

```xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="com.gunshippenguin.openflood"
    android:versionCode="1"
    android:versionName="1.0.0">
    <uses-sdk android:minSdkVersion="21" android:targetSdkVersion="30" />
    <application android:label="@string/app_name">
        <activity android:name=".GameActivity" android:exported="true"
            android:screenOrientation="portrait">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
```

```xml
<resources>
    <string name="app_name">Open Flood</string>
    <string name="win_game_title">Excellent</string>
    <string name="lose_game_title">Game Over</string>
    <string name="new_game">New Game</string>
</resources>
```
