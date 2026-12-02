package gmd.wintersnow.installer;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public final class InstallResultReceiver extends BroadcastReceiver {
    static final String RESULT="gmd.wintersnow.installer.INSTALL_RESULT";
    @Override public void onReceive(Context context,Intent intent){
        if(RESULT.equals(intent.getAction()))Library.get(context).installationResult(intent);
    }
}
