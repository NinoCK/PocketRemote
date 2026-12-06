package org.nslabs.ir_blaster.pocketcards

import android.app.PendingIntent
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.drawable.Icon
import android.hardware.ConsumerIrManager
import android.net.Uri
import android.os.Bundle
import org.nslabs.ir_blaster.DeviceControlsService
import org.nslabs.ir_blaster.MainActivity
import org.nslabs.ir_blaster.R

/**
 * PocketRemote's side of the Pocket cards contract, version 1 (docs/contracts/pocket-cards.md): one
 * card per remote the user marked ("Show in PocketLauncher"), id `remote:<remote id>`, titled with
 * the remote's name, its chosen buttons as the card's actions.
 *
 * Only the phone's current home app may read; anything else gets a [SecurityException]. The reply is
 * built from what [PocketCardsStore] already holds, so it answers at once.
 */
class PocketCardsProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle? {
        val ctx = context ?: return null
        if (method != METHOD_CARDS) return null
        val caller = callingPackage
        if (caller == null || caller != defaultHomePackage(ctx)) {
            throw SecurityException("Pocket cards are only offered to the default home app")
        }
        val cards = ArrayList<Bundle>()
        PocketCardsStore.load(ctx).take(MAX_CARDS).forEach { cards.add(buildCard(ctx, it)) }
        return Bundle().apply {
            putInt("version", CONTRACT_VERSION)
            putParcelableArrayList("cards", cards)
        }
    }

    private fun buildCard(ctx: Context, remote: PocketCardRemote): Bundle {
        val nativeSend = canSendNatively(ctx)
        val actions = ArrayList<Bundle>()
        remote.buttons.take(MAX_ACTIONS).forEach { button ->
            actions.add(
                Bundle().apply {
                    putString("label", button.label)
                    glyphRes(button.glyph)?.let { putParcelable("icon", Icon.createWithResource(ctx, it)) }
                    putParcelable(
                        "intent",
                        if (nativeSend && button.pattern != null) sendIntent(ctx, remote, button)
                        else openAppIntent(ctx, remote, button),
                    )
                },
            )
        }
        return Bundle().apply {
            putString("id", "remote:${remote.id}")
            putString("title", remote.name)
            putParcelable("intent", openAppIntent(ctx, remote, null))
            putParcelableArrayList("actions", actions)
        }
    }

    /** Sends the button through the receiver, without opening the app. */
    private fun sendIntent(ctx: Context, remote: PocketCardRemote, button: PocketCardButton): PendingIntent {
        val intent = Intent(ctx, PocketCardActionReceiver::class.java).apply {
            action = PocketCardActionReceiver.ACTION_SEND
            // A distinct data URI keeps each button's PendingIntent apart, as the contract asks.
            data = Uri.parse("pocketremote://card/${remote.id}/${Uri.encode(button.id)}")
            putExtra(PocketCardActionReceiver.EXTRA_REMOTE_ID, remote.id)
            putExtra(PocketCardActionReceiver.EXTRA_BUTTON_ID, button.id)
        }
        return PendingIntent.getBroadcast(ctx, requestCode(remote, button.id), intent, FLAGS)
    }

    /**
     * Opens the app on the remote; with a [button] it also asks the app to send that button, for
     * phones whose IR emitter is not the selected transmitter (USB and audio transmitters live in
     * Flutter) or whose signal could not be worked out natively.
     */
    private fun openAppIntent(ctx: Context, remote: PocketCardRemote, button: PocketCardButton?): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            data = Uri.parse("pocketremote://open/${remote.id}" + (button?.let { "/${Uri.encode(it.id)}" } ?: ""))
            putExtra(EXTRA_SHORTCUT_ACTION, "open_remote:${remote.id}")
            if (button != null) putExtra(DeviceControlsService.EXTRA_CONTROL_BUTTON_ID, button.id)
        }
        return PendingIntent.getActivity(ctx, requestCode(remote, button?.id), intent, FLAGS)
    }

    private fun requestCode(remote: PocketCardRemote, buttonId: String?): Int =
        31 * (31 * remote.id + (buttonId?.hashCode() ?: 0)) + if (buttonId == null) 1 else 2

    private fun glyphRes(glyph: String?): Int? = when (glyph) {
        "power" -> R.drawable.ic_dc_power
        "mute" -> R.drawable.ic_dc_mute
        "volume_up" -> R.drawable.ic_dc_volume_up
        "volume_down" -> R.drawable.ic_dc_volume_down
        else -> null
    }

    override fun query(uri: Uri, projection: Array<String>?, selection: String?, selectionArgs: Array<String>?, sortOrder: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<String>?): Int = 0

    companion object {
        private const val METHOD_CARDS = "cards"
        private const val CONTRACT_VERSION = 1
        private const val MAX_CARDS = 4
        private const val MAX_ACTIONS = 4
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        /** Same extra MainActivity reads for app shortcuts; the Dart side opens `open_remote:<id>`. */
        private const val EXTRA_SHORTCUT_ACTION = "org.nslabs.irblaster.SHORTCUT_ACTION"

        /**
         * The default home app's package, or null when there is none (the resolver then answers with
         * the system chooser, package `android`).
         */
        fun defaultHomePackage(ctx: Context): String? {
            val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
            val pkg = ctx.packageManager
                .resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName
            return pkg?.takeIf { it != "android" }
        }

        /**
         * Whether a card button can be sent by the phone's own emitter: the app's selected
         * transmitter is "internal" and the phone has an emitter. Otherwise the button opens the app.
         */
        fun canSendNatively(ctx: Context): Boolean {
            val selected = ctx.getSharedPreferences("ir_blaster_prefs", Context.MODE_PRIVATE)
                .getString("tx_type", "INTERNAL")
            if (selected != "INTERNAL") return false
            val mgr = ctx.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager
            return mgr?.hasIrEmitter() == true
        }
    }
}
