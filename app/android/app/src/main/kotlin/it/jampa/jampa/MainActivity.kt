package it.jampa.jampa

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var attesaSempre: MethodChannel.Result? = null

    /** Posizione con l'app chiusa: i comandi arrivano da lib/posizione.dart. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jampa/posizione")
            .setMethodCallHandler { m, esito ->
                when (m.method) {
                    "permessoSempre" -> esito.success(PosizioneSfondo.permessoSempre(this))
                    "giaChiesto" -> esito.success(PosizioneSfondo.giaChiesto(this))
                    "segnaChiesto" -> {
                        PosizioneSfondo.segnaChiesto(this)
                        esito.success(null)
                    }
                    "chiediSempre" -> chiediSempre(esito)
                    "attiva" -> esito.success(PosizioneSfondo.attiva(this))
                    "avvia" -> {
                        PosizioneSfondo.avvia(
                            this,
                            m.argument<String>("chiave")!!,
                            m.argument<String>("url")!!,
                            m.argument<String>("apiKey")!!,
                            m.argument<String>("province")!!,
                        )
                        esito.success(null)
                    }
                    "riprendi" -> {
                        PosizioneSfondo.riprendi(this)
                        esito.success(null)
                    }
                    "ferma" -> {
                        PosizioneSfondo.ferma(this)
                        esito.success(null)
                    }
                    else -> esito.notImplemented()
                }
            }
    }

    /**
     * Chiede "Consenti sempre". Da Android 11 si apre la pagina dei permessi e
     * la scelta la fa la persona lì; prima compare una finestra.
     */
    private fun chiediSempre(esito: MethodChannel.Result) {
        PosizioneSfondo.segnaChiesto(this)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || PosizioneSfondo.permessoSempre(this)) {
            esito.success(PosizioneSfondo.permessoSempre(this))
            return
        }
        attesaSempre?.success(false)
        attesaSempre = esito
        requestPermissions(arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), CODICE_SEMPRE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        if (requestCode == CODICE_SEMPRE) {
            attesaSempre?.success(PosizioneSfondo.permessoSempre(this))
            attesaSempre = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Canali delle notifiche push (suono e banner in alto).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canale = NotificationChannel(
                "promozioni",
                "Promozioni",
                NotificationManager.IMPORTANCE_HIGH,
            )
            canale.description = "Le promozioni dei negozi vicino a te"
            val segnalazioni = NotificationChannel(
                "segnalazioni",
                "Segnalazioni",
                NotificationManager.IMPORTANCE_HIGH,
            )
            segnalazioni.description = "Solo per l'amministratore di Jampa"
            getSystemService(NotificationManager::class.java)
                .createNotificationChannels(listOf(canale, segnalazioni))
        }
    }

    private companion object {
        const val CODICE_SEMPRE = 4801
    }
}
