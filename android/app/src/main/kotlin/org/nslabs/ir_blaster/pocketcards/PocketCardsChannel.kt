package org.nslabs.ir_blaster.pocketcards

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The channel Dart uses to hand the marked remotes to [PocketCardsStore]
 * (`lib/state/pocket_cards.dart`): one method, `update`, with the payload as a JSON string.
 */
object PocketCardsChannel {
    private const val CHANNEL = "org.nslabs/pocket_cards"

    fun register(engine: FlutterEngine, context: Context) {
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val payload = call.arguments as? String
                    if (payload == null) {
                        result.error("bad_args", "update needs the payload as a string", null)
                    } else {
                        PocketCardsStore.save(app, payload)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
