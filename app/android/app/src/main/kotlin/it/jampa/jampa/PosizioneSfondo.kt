package it.jampa.jampa

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.location.Location
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import java.net.HttpURLConnection
import java.net.URL
import java.text.Normalizer
import java.util.Locale
import kotlin.concurrent.thread
import org.json.JSONObject

/**
 * Posizione con l'app chiusa (permesso "Consenti sempre"), senza notifica fissa.
 *
 * Android sveglia [PosizioneReceiver] ogni tanto (circa ogni 15 minuti, a volte
 * meno spesso per risparmiare batteria) e la posizione parte verso il database
 * con una chiave che serve solo a questo (vedi supabase/11_play_store.sql).
 */
object PosizioneSfondo {
    private const val ARCHIVIO = "jampa_posizione"
    private const val TAG = "JampaPosizione"
    private const val INTERVALLO_MS = 15 * 60 * 1000L
    private const val INTERVALLO_MINIMO_MS = 5 * 60 * 1000L

    private fun dati(c: Context) = c.getSharedPreferences(ARCHIVIO, Context.MODE_PRIVATE)

    fun permessoSempre(c: Context): Boolean {
        fun ha(p: String) =
            ContextCompat.checkSelfPermission(c, p) == PackageManager.PERMISSION_GRANTED
        val inUso = ha(Manifest.permission.ACCESS_FINE_LOCATION) ||
            ha(Manifest.permission.ACCESS_COARSE_LOCATION)
        return inUso && (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ha(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
    }

    /** Vero se "Consenti sempre" è già stato proposto (non si insiste a ogni avvio). */
    fun giaChiesto(c: Context) = dati(c).getBoolean("chiesto", false)

    fun segnaChiesto(c: Context) = dati(c).edit().putBoolean("chiesto", true).apply()

    fun attiva(c: Context) = dati(c).contains("chiave")

    fun avvia(c: Context, chiave: String, url: String, apiKey: String, province: String) {
        dati(c).edit()
            .putString("chiave", chiave)
            .putString("url", url)
            .putString("apiKey", apiKey)
            .putString("province", province)
            .apply()
        riprendi(c)
    }

    /** Chiede ad Android gli aggiornamenti (anche dopo un riavvio del telefono). */
    @SuppressLint("MissingPermission")
    fun riprendi(c: Context) {
        if (!attiva(c) || !permessoSempre(c)) return
        val richiesta =
            LocationRequest.Builder(Priority.PRIORITY_BALANCED_POWER_ACCURACY, INTERVALLO_MS)
                .setMinUpdateIntervalMillis(INTERVALLO_MINIMO_MS)
                .build()
        LocationServices.getFusedLocationProviderClient(c)
            .requestLocationUpdates(richiesta, intento(c))
            .addOnFailureListener { Log.w(TAG, "Aggiornamenti non avviati", it) }
    }

    fun ferma(c: Context) {
        dati(c).edit().remove("chiave").apply()
        LocationServices.getFusedLocationProviderClient(c).removeLocationUpdates(intento(c))
    }

    private fun intento(c: Context): PendingIntent {
        // Modificabile: è Android a scriverci dentro la posizione.
        val mutabile =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        return PendingIntent.getBroadcast(
            c,
            0,
            Intent(c, PosizioneReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or mutabile,
        )
    }

    /** Manda la posizione al database. Da chiamare fuori dal thread principale. */
    fun invia(c: Context, p: Location) {
        val d = dati(c)
        val chiave = d.getString("chiave", null) ?: return
        val luogo = luogo(c, p, d.getString("province", null))
        val corpo = JSONObject()
            .put("p_chiave", chiave)
            .put("p_lat", p.latitude)
            .put("p_lng", p.longitude)
            .put("p_comune", luogo?.let { pulito(it.locality) ?: pulito(it.subAdminArea) })
            .put("p_provincia", sigla(luogo?.subAdminArea, d.getString("province", null)))
            .put("p_regione", pulito(luogo?.adminArea))
        val rete = URL("${d.getString("url", "")}/rest/v1/rpc/aggiorna_posizione_telefono")
            .openConnection() as HttpURLConnection
        try {
            rete.requestMethod = "POST"
            rete.connectTimeout = 8000
            rete.readTimeout = 8000
            rete.doOutput = true
            rete.setRequestProperty("Content-Type", "application/json")
            rete.setRequestProperty("apikey", d.getString("apiKey", ""))
            rete.outputStream.use { it.write(corpo.toString().toByteArray()) }
            val risposta = rete.responseCode
            if (risposta != 200) {
                Log.w(TAG, "Posizione non inviata: $risposta")
                return
            }
            val valida = rete.inputStream.use { it.readBytes().decodeToString().trim() }
            // La chiave non vale più (uscita, consenso tolto, altro telefono): basta.
            // Se nel frattempo l'app ne ha messa una nuova, quella resta.
            if (valida == "false" && d.getString("chiave", null) == chiave) ferma(c)
        } finally {
            rete.disconnect()
        }
    }

    @Suppress("DEPRECATION") // la versione nuova c'è solo da Android 13
    private fun luogo(c: Context, p: Location, province: String?): Address? = try {
        if (province == null || !Geocoder.isPresent()) null
        else Geocoder(c, Locale.ITALY).getFromLocation(p.latitude, p.longitude, 1)?.firstOrNull()
    } catch (e: Exception) {
        null // senza rete o servizio: il database tiene il comune di prima
    }

    private fun pulito(s: String?) = s?.trim()?.ifEmpty { null }

    /** Sigla della provincia, come siglaProvincia() in lib/posizione.dart. */
    internal fun sigla(nome: String?, province: String?): String? {
        val t = pulito(nome) ?: return null
        if (Regex("^[A-Z]{2}$").matches(t)) return t
        val elenco = JSONObject(province ?: "{}")
        var k = Normalizer.normalize(t.lowercase(Locale.ITALY), Normalizer.Form.NFD)
            .replace(Regex("\\p{M}+"), "")
            .replace('’', '\'')
            .replace(Regex("\\s+"), " ")
        for (via in PREFISSI) k = k.removePrefix(via)
        return elenco.optString(k).ifEmpty { t }
    }

    private val PREFISSI = listOf(
        "citta metropolitana di ",
        "citta metropolitana ",
        "libero consorzio comunale di ",
        "provincia autonoma di ",
        "provincia di ",
        "provincia del ",
        "provincia della ",
        "provincia dell'",
        "province of ",
        "metropolitan city of ",
    )
}

/** Riceve la posizione da Android, anche con l'app chiusa. */
class PosizioneReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val p = LocationResult.extractResult(i)?.lastLocation ?: return
        val fine = goAsync()
        thread {
            try {
                PosizioneSfondo.invia(c.applicationContext, p)
            } catch (e: Exception) {
                Log.w("JampaPosizione", "Posizione non inviata", e)
            } finally {
                fine.finish()
            }
        }
    }
}

/** Dopo un riavvio o un aggiornamento dell'app Android dimentica le richieste. */
class RiavvioReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_BOOT_COMPLETED ||
            i.action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            PosizioneSfondo.riprendi(c.applicationContext)
        }
    }
}
