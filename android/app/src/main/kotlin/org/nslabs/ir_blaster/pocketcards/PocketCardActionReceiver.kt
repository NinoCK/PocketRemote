package org.nslabs.ir_blaster.pocketcards

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.hardware.ConsumerIrManager
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import org.nslabs.ir_blaster.DeviceControlsService
import org.nslabs.ir_blaster.InternalIrTransmitter
import org.nslabs.ir_blaster.MainActivity

/**
 * Sends a Pocket card button with the phone's built-in IR emitter, without opening the app. Not
 * exported: only the PendingIntents [PocketCardsProvider] hands to PocketLauncher reach it.
 *
 * If the emitter refuses (the stored signal went stale, the transmitter changed since the card was
 * built), it falls back to opening the app on the remote and sending there, and says so; it never
 * does nothing quietly.
 */
class PocketCardActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_SEND) return
        val remoteId = intent.getIntExtra(EXTRA_REMOTE_ID, 0)
        val buttonId = intent.getStringExtra(EXTRA_BUTTON_ID).orEmpty()
        val app = context.applicationContext
        val pending = goAsync()
        Thread {
            try {
                val button = PocketCardsStore.findButton(app, remoteId, buttonId)
                val pattern = button?.pattern
                val sent = button != null && pattern != null &&
                    PocketCardsProvider.canSendNatively(app) &&
                    InternalIrTransmitter(app.getSystemService(ConsumerIrManager::class.java))
                        .transmitRaw(button.frequencyHz, pattern)
                if (!sent) openApp(app, remoteId, buttonId)
            } finally {
                pending.finish()
            }
        }.start()
    }

    private fun openApp(context: Context, remoteId: Int, buttonId: String) {
        try {
            context.startActivity(
                Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra("org.nslabs.irblaster.SHORTCUT_ACTION", "open_remote:$remoteId")
                    putExtra(DeviceControlsService.EXTRA_CONTROL_BUTTON_ID, buttonId)
                },
            )
            toast(context, "Opening PocketRemote to send the button")
        } catch (_: Throwable) {
            toast(context, "Could not send the button")
        }
    }

    private fun toast(context: Context, message: String) {
        Handler(Looper.getMainLooper()).post {
            Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
        }
    }

    companion object {
        const val ACTION_SEND = "io.github.ninock.pocketremote.action.SEND_POCKET_CARD_BUTTON"
        const val EXTRA_REMOTE_ID = "remote_id"
        const val EXTRA_BUTTON_ID = "button_id"
    }
}
