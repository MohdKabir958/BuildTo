package com.grozo.clerk

import android.app.Activity
import android.content.Intent
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.session.GetTokenOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout

/**
 * Auth bridge with epoch guards:
 * - A pending authenticate result is tied to its own [PendingAuth]; only
 *   that instance may clear/reply it, exactly once.
 * - Sign-out and session switch bump [epoch], cancel any pending auth
 *   (AUTH_CANCELLED) and finish the auth activity, so a late auth success
 *   can never resurrect a signed-out or switched identity.
 * - Sign-out / set-active / reads serialize on [mutex]; authenticate is
 *   reserved synchronously (AUTH_BUSY before any ready() wait) and is
 *   rejected while a mutation is in flight.
 */
class GrozoClerkBridge(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val methods = MethodChannel(messenger, "in.grozo/clerk")
    private val events = EventChannel(messenger, "in.grozo/clerk/events")
    private val mutex = Mutex()
    private var listener: EventChannel.EventSink? = null
    private var collector: Job? = null
    private var pending: PendingAuth? = null
    @Volatile private var epoch: Long = 0
    private var mutating: Int = 0
    private val authRequest = 41623

    private class PendingAuth(val result: MethodChannel.Result, val epoch: Long) {
        var replied: Boolean = false
        var timeout: Job? = null
    }

    init { methods.setMethodCallHandler(this); events.setStreamHandler(this) }

    private fun snapshot(): Map<String, Any?> {
        val signedIn = Clerk.isAuthFlowComplete && Clerk.session != null
        // Identity fields are null unless auth is complete with a session.
        return mapOf(
            "ready" to Clerk.isInitialized.value,
            "signedIn" to signedIn,
            "userId" to if (signedIn) Clerk.user?.id else null,
            "sessionId" to if (signedIn) Clerk.session?.id else null,
            "name" to if (signedIn) {
                listOfNotNull(Clerk.user?.firstName, Clerk.user?.lastName)
                    .joinToString(" ").ifBlank { null }
            } else null,
            "email" to if (signedIn) Clerk.user?.primaryEmailAddress?.emailAddress else null,
        )
    }

    private suspend fun ready() {
        GrozoClerkRuntime.configure(activity)
        check(GrozoClerkRuntime.isConfigured())
        withTimeout(20_000) { Clerk.isInitialized.first { it } }
    }

    private fun collectState() {
        if (!GrozoClerkRuntime.isConfigured() || listener == null) return
        collector?.cancel()
        collector = scope.launch {
            combine(Clerk.isInitialized, Clerk.sessionFlow, Clerk.isAuthFlowCompleteFlow) { _, _, _ -> snapshot() }
                .collect { if (mutating == 0) listener?.success(it) }
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) { listener = sink; collectState() }
    override fun onCancel(arguments: Any?) { collector?.cancel(); collector = null; listener = null }

    /** Reply to [mine] exactly once, clearing pending only if it is still [mine]. */
    private fun replyPending(mine: PendingAuth, success: Map<String, Any?>?, errorCode: String?, errorMessage: String?) {
        if (pending === mine) pending = null
        mine.timeout?.cancel(); mine.timeout = null
        if (mine.replied) return
        mine.replied = true
        if (errorCode != null) mine.result.error(errorCode, errorMessage, null)
        else mine.result.success(success)
    }

    /** Cancel pending auth (sign-out, switch, timeout, detach) and close its UI. */
    private fun cancelPendingAuth(code: String, message: String) {
        val mine = pending
        if (mine != null) replyPending(mine, null, code, message)
        GrozoClerkAuthActivity.finishCurrent()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // Synchronous reservation: AUTH_BUSY / invalid mode are decided
        // before ready() can suspend and let a second call race in.
        var mine: PendingAuth? = null
        when (call.method) {
            "authenticate" -> {
                val mode = call.argument<String>("mode") ?: "signInOrUp"
                if (mode !in setOf("signInOrUp", "signIn", "signUp")) {
                    result.error("INVALID_AUTH_MODE", "Unsupported sign-in flow.", null)
                    return
                }
                if (pending != null || mutating > 0) {
                    result.error("AUTH_BUSY", "A sign-in is already open.", null)
                    return
                }
                val auth = PendingAuth(result, epoch)
                mine = auth
                pending = auth
                auth.timeout = scope.launch {
                    delay(AUTH_TIMEOUT_MS)
                    if (pending === auth) {
                        epoch++
                        cancelPendingAuth("AUTH_TIMEOUT", "Sign-in timed out. Try again.")
                    }
                }
            }
            "signOut", "setActiveSession" -> mutating++
        }
        scope.launch {
            try {
                when (call.method) {
                    "signOut" -> {
                        // Cancel pending auth immediately, before waiting
                        // for the mutex, and invalidate its epoch.
                        epoch++
                        cancelPendingAuth("AUTH_CANCELLED", "Sign-in was cancelled by sign-out.")
                        mutex.withLock {
                            var remote = false
                            try { ready(); remote = withTimeout(15_000) { Clerk.auth.signOut() } is ClerkResult.Success }
                            catch (_: TimeoutCancellationException) { /* local removal still required */ }
                            catch (cancel: CancellationException) { throw cancel }
                            catch (_: Exception) { /* no false claim of provider revocation */ }
                            collector?.cancel()
                            GrozoClerkRuntime.clearLocal(activity)
                            collectState()
                            result.success(mapOf("localCleared" to true, "remoteRevoked" to remote))
                        }
                    }
                    "authenticate" -> {
                        val auth = mine!!
                        ready(); collectState()
                        // Sign-out/switch/timeout while ready() waited has
                        // already replied AUTH_CANCELLED; do not open UI.
                        if (pending !== auth || auth.epoch != epoch) return@launch
                        activity.startActivityForResult(
                            Intent(activity, GrozoClerkAuthActivity::class.java)
                                .putExtra("mode", call.argument<String>("mode") ?: "signInOrUp")
                                .putExtra("epoch", auth.epoch),
                            authRequest,
                        )
                    }
                    "setActiveSession" -> {
                        epoch++
                        val switchEpoch = epoch
                        cancelPendingAuth("AUTH_CANCELLED", "Sign-in was cancelled by account switch.")
                        mutex.withLock {
                            ready(); collectState()
                            if (switchEpoch != epoch) {
                                result.error("AUTH_CANCELLED", "Account switch was cancelled.", null)
                                return@withLock
                            }
                            val id = call.argument<String>("sessionId") ?: ""
                            // Only SDK-held active sessions are switchable; no user-provided token import.
                            if (Clerk.sessionsFlow.value.none { it.id == id && it.status.name == "ACTIVE" }) {
                                result.error("SESSION_SWITCH_FAILED", "Could not switch account.", null)
                                return@withLock
                            }
                            when (val response = withTimeout(20_000) { Clerk.auth.setActive(id) }) {
                                is ClerkResult.Success ->
                                    if (switchEpoch != epoch) {
                                        result.error("AUTH_CANCELLED", "Account switch was cancelled.", null)
                                    } else result.success(snapshot())
                                is ClerkResult.Failure ->
                                    result.error("SESSION_SWITCH_FAILED", "Could not switch account.", null)
                            }
                        }
                    }
                    "initialize", "session" -> mutex.withLock {
                        ready(); collectState(); result.success(snapshot())
                    }
                    "getToken" -> mutex.withLock {
                        ready(); collectState()
                        if (!Clerk.isAuthFlowComplete || Clerk.session == null) {
                            result.success(null); return@withLock
                        }
                        val tokenEpoch = epoch
                        when (val response = withTimeout(20_000) {
                            Clerk.auth.getToken(GetTokenOptions(skipCache = call.argument<Boolean>("forceRefresh") == true))
                        }) {
                            is ClerkResult.Success ->
                                result.success(if (tokenEpoch == epoch) response.value else null)
                            is ClerkResult.Failure ->
                                result.error("TOKEN_UNAVAILABLE", "Could not renew the session. Check your connection.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: TimeoutCancellationException) {
                if (mine != null) replyPending(mine, null, "CLERK_TIMEOUT", "Secure sign-in timed out. Check your connection and retry.")
                else result.error("CLERK_TIMEOUT", "Secure sign-in timed out. Check your connection and retry.", null)
            } catch (cancel: CancellationException) {
                if (mine != null && pending === mine) {
                    replyPending(mine, null, "AUTH_CANCELLED", "Sign-in was cancelled.")
                }
                throw cancel
            } catch (_: Exception) {
                // Clear pending only when it is still this call's result.
                if (mine != null) replyPending(mine, null, "CLERK_UNAVAILABLE", "Secure sign-in is unavailable or not configured. Contact Splyzo support.")
                else result.error("CLERK_UNAVAILABLE", "Secure sign-in is unavailable or not configured. Contact Splyzo support.", null)
            } finally {
                if (call.method == "signOut" || call.method == "setActiveSession") mutating--
            }
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != authRequest) return false
        val mine = pending ?: return true // Late result after cancel: consumed, never resurrects.
        if (mine.epoch != epoch) {
            replyPending(mine, null, "AUTH_CANCELLED", "Sign-in was cancelled.")
            return true
        }
        // RESULT_OK without a complete session is a cancellation, not success.
        if (resultCode == Activity.RESULT_OK && Clerk.isAuthFlowComplete && Clerk.session != null) {
            replyPending(mine, snapshot(), null, null)
        } else {
            replyPending(mine, null, "AUTH_CANCELLED", "Sign-in was cancelled.")
        }
        return true
    }

    fun detach() {
        epoch++
        cancelPendingAuth("AUTH_CANCELLED", "Authentication activity was detached.")
        onCancel(null); methods.setMethodCallHandler(null); events.setStreamHandler(null); scope.cancel()
    }

    private companion object { const val AUTH_TIMEOUT_MS = 10 * 60 * 1000L }
}
