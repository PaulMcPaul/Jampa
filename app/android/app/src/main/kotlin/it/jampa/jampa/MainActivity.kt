package it.jampa.jampa

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Canale "Promozioni" per le notifiche push (suono e banner in alto).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canale = NotificationChannel(
                "promozioni",
                "Promozioni",
                NotificationManager.IMPORTANCE_HIGH,
            )
            canale.description = "Le promozioni dei negozi vicino a te"
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(canale)
        }
    }
}
