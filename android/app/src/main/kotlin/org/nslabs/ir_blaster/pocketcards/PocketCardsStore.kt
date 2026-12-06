package org.nslabs.ir_blaster.pocketcards

import android.content.Context
import android.net.Uri
import org.json.JSONObject

/** One button on a Pocket card. [pattern] is null when its signal could not be previewed in Dart. */
data class PocketCardButton(
    val id: String,
    val label: String,
    val glyph: String?,
    val frequencyHz: Int,
    val pattern: IntArray?,
)

/** One marked remote: a card of at most four buttons. */
data class PocketCardRemote(
    val id: Int,
    val name: String,
    val buttons: List<PocketCardButton>,
)

/**
 * What Dart last told us about the marked remotes (`lib/state/pocket_cards.dart` writes it on every
 * change of the remotes). The frequency and pattern are worked out in Dart by the same code that
 * sends from the app, so a card button can transmit natively without Flutter running: this is the
 * same approach the home-screen widget and the quick tiles use.
 */
object PocketCardsStore {
    private const val PREFS_NAME = "pocket_cards"
    private const val KEY_PAYLOAD = "payload_v1"

    /** The provider's authority, `<applicationId>.pocketcards` (docs/contracts/pocket-cards.md). */
    fun authority(context: Context): String = context.packageName + ".pocketcards"

    /** Saves the payload sent by Dart and tells PocketLauncher the cards changed. */
    fun save(context: Context, payload: String) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit().putString(KEY_PAYLOAD, payload).apply()
        notifyChanged(context)
    }

    /** Tells PocketLauncher to ask for the cards again. */
    fun notifyChanged(context: Context) {
        context.contentResolver.notifyChange(Uri.parse("content://${authority(context)}/cards"), null)
    }

    /** The marked remotes in order, or none while the "Show cards in PocketLauncher" switch is off. */
    fun load(context: Context): List<PocketCardRemote> {
        val raw = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_PAYLOAD, null)
        return parse(raw)
    }

    fun findButton(context: Context, remoteId: Int, buttonId: String): PocketCardButton? =
        load(context).firstOrNull { it.id == remoteId }?.buttons?.firstOrNull { it.id == buttonId }

    fun parse(raw: String?): List<PocketCardRemote> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val root = JSONObject(raw)
            if (!root.optBoolean("enabled", true)) return emptyList()
            val remotes = root.optJSONArray("remotes") ?: return emptyList()
            (0 until remotes.length()).mapNotNull { i ->
                val r = remotes.optJSONObject(i) ?: return@mapNotNull null
                val buttons = r.optJSONArray("buttons")?.let { arr ->
                    (0 until arr.length()).mapNotNull { j -> arr.optJSONObject(j)?.let(::parseButton) }
                }.orEmpty()
                if (buttons.isEmpty()) return@mapNotNull null
                PocketCardRemote(r.optInt("id"), r.optString("name"), buttons)
            }
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun parseButton(o: JSONObject): PocketCardButton? {
        val id = o.optString("id").trim()
        if (id.isEmpty()) return null
        val arr = o.optJSONArray("pattern")
        val pattern = arr?.let { IntArray(it.length()) { k -> it.optInt(k, 0) } }
            ?.takeIf { p -> p.isNotEmpty() && p.all { it > 0 } }
        return PocketCardButton(
            id = id,
            label = o.optString("label"),
            glyph = o.optString("glyph").ifBlank { null },
            frequencyHz = o.optInt("frequencyHz", 0),
            pattern = pattern,
        )
    }
}
