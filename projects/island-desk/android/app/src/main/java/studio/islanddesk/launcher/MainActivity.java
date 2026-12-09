package studio.islanddesk.launcher;

import android.graphics.Color;
import android.os.Bundle;
import android.view.WindowManager;

import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    static final int CLAY_BASE = Color.rgb(39, 34, 63);

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(LauncherPlugin.class);
        super.onCreate(savedInstanceState);
        getWindow().setStatusBarColor(CLAY_BASE);
        getWindow().setNavigationBarColor(CLAY_BASE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
    }
}
