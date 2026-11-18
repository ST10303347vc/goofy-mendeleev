import secrets
import sys
import time
from threading import Lock

from flask import jsonify, request, session

try:
    if sys.platform == "win32":
        import webauthn
        from webauthn.helpers.exceptions import WebAuthnException
        from webauthn.helpers.structs import (
            AuthenticatorAttachment,
            AuthenticatorSelectionCriteria,
            AuthenticatorTransport,
            CredentialDeviceType,
            PublicKeyCredentialDescriptor,
            PublicKeyCredentialHint,
            ResidentKeyRequirement,
            UserVerificationRequirement,
        )
    else:
        webauthn = None
except ImportError:
    webauthn = None


RP_ID = "localhost"
CHALLENGE_LIFETIME = 120
MAX_CHALLENGES = 32
PUBLIC_ENDPOINTS = {
    "get_windows_health", "get_public_progress", "hello_status", "hello_options", "hello_verify", "hello_lock",
    "hello_disable",
}


def init_hello_storage(conn):
    if sys.platform != "win32":
        return
    conn.execute("""
        CREATE TABLE IF NOT EXISTS windows_hello (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            credential_id BLOB NOT NULL,
            public_key BLOB NOT NULL,
            sign_count INTEGER NOT NULL,
            generation INTEGER NOT NULL
        )
    """)


def _enrollment(conn):
    return conn.execute("SELECT * FROM windows_hello WHERE id = 1").fetchone()


def _generation(enrollment):
    return enrollment["generation"] if enrollment is not None else None


def _enabled(enrollment):
    return enrollment is not None and bool(enrollment["credential_id"])


def _local_origin():
    port = request.environ.get("SERVER_PORT", "80")
    return f"http://localhost:{port}" if port != "80" else "http://localhost"


def _at_local_origin():
    return request.host_url.rstrip("/") == _local_origin()


def _unlocked(enrollment):
    return not _enabled(enrollment) or (_at_local_origin() and session.get("hello_generation") == _generation(enrollment))


def _status(enrollment):
    return {
        "supported": sys.platform == "win32" and webauthn is not None and _at_local_origin(),
        "enabled": _enabled(enrollment),
        "unlocked": _unlocked(enrollment),
        "local_origin": _local_origin() if sys.platform == "win32" else None,
    }


def _error(message, status):
    return jsonify({"error": message}), status


def _mutation_error():
    if not _at_local_origin() or request.headers.get("Origin") != _local_origin():
        return _error("Open the app at localhost to use Windows Hello.", 403)
    if request.mimetype != "application/json":
        return _error("Send a JSON request to use Windows Hello.", 415)
    if webauthn is None:
        return _error("Windows Hello is unavailable in this app environment.", 503)
    request.max_content_length = 64 * 1024
    if not isinstance(request.get_json(silent=True), dict):
        return _error("Send a JSON object to use Windows Hello.", 400)
    return None


def install_hello_gate(app, database):
    @app.get("/api/hello/status")
    def hello_status():
        if sys.platform != "win32":
            return jsonify(_status(None))
        with database() as conn:
            return jsonify(_status(_enrollment(conn)))

    if sys.platform != "win32":
        return

    app.config.update(SECRET_KEY=secrets.token_bytes(32), SESSION_COOKIE_NAME="goofy_hello",
                      SESSION_COOKIE_SAMESITE="Strict", SESSION_COOKIE_HTTPONLY=True)
    challenges = {}
    challenge_lock = Lock()

    @app.before_request
    def require_hello():
        if request.path.startswith("/api/") and request.endpoint not in PUBLIC_ENDPOINTS:
            with database() as conn:
                if not _unlocked(_enrollment(conn)):
                    return _error("Unlock with Windows Hello to continue.", 423)

    @app.after_request
    def prevent_framing(response):
        response.headers["X-Frame-Options"] = "DENY"
        return response

    @app.post("/api/hello/<action>/options")
    def hello_options(action):
        if action not in ("enroll", "unlock"):
            return _error("Unknown Windows Hello action.", 404)
        error = _mutation_error()
        if error:
            return error

        with database() as conn:
            enrollment = _enrollment(conn)
        if action == "enroll" and not _enabled(enrollment):
            options = webauthn.generate_registration_options(
                rp_id=RP_ID,
                rp_name="Goofy Mendeleev",
                user_name="Local account",
                timeout=CHALLENGE_LIFETIME * 1000,
                authenticator_selection=AuthenticatorSelectionCriteria(
                    authenticator_attachment=AuthenticatorAttachment.PLATFORM,
                    resident_key=ResidentKeyRequirement.DISCOURAGED,
                    user_verification=UserVerificationRequirement.REQUIRED,
                ),
                hints=[PublicKeyCredentialHint.CLIENT_DEVICE],
            )
        elif action == "unlock" and _enabled(enrollment):
            options = webauthn.generate_authentication_options(
                rp_id=RP_ID,
                timeout=CHALLENGE_LIFETIME * 1000,
                allow_credentials=[PublicKeyCredentialDescriptor(
                    id=enrollment["credential_id"], transports=[AuthenticatorTransport.INTERNAL],
                )],
                user_verification=UserVerificationRequirement.REQUIRED,
            )
        else:
            return _error("This Windows Hello action is no longer available.", 409)

        client_id = session.setdefault("hello_client", secrets.token_urlsafe(24))
        with challenge_lock:
            now = time.monotonic()
            for client, pending in list(challenges.items()):
                if pending[0] <= now:
                    challenges.pop(client)
            challenges.pop(client_id, None)
            if len(challenges) >= MAX_CHALLENGES:
                challenges.pop(next(iter(challenges)))
            challenges[client_id] = (now + CHALLENGE_LIFETIME, action, _generation(enrollment), options.challenge)
        return app.response_class(webauthn.options_to_json(options), mimetype="application/json")

    @app.post("/api/hello/<action>/verify")
    def hello_verify(action):
        if action not in ("enroll", "unlock"):
            return _error("Unknown Windows Hello action.", 404)
        error = _mutation_error()
        if error:
            return error

        with challenge_lock:
            pending = challenges.pop(session.get("hello_client"), None)
        if pending is None or pending[0] <= time.monotonic() or pending[1] != action:
            return _error("The Windows Hello request expired. Try again.", 400)
        _, _, generation, challenge = pending
        credential = request.get_json()
        expected = {
            "credential": credential,
            "expected_challenge": challenge,
            "expected_rp_id": RP_ID,
            "expected_origin": _local_origin(),
            "require_user_verification": True,
        }

        with database(write=True) as conn:
            enrollment = _enrollment(conn)
            if generation != _generation(enrollment):
                return _error("The app lock changed. Try again.", 409)
            try:
                if action == "enroll" and not _enabled(enrollment):
                    if credential.get("authenticatorAttachment") != "platform":
                        return _error("Choose the platform authenticator on this Windows device.", 400)
                    registration = webauthn.verify_registration_response(**expected)
                    if registration.credential_device_type != CredentialDeviceType.SINGLE_DEVICE:
                        return _error("Choose a passkey stored on this Windows device.", 400)
                    conn.execute(
                        "INSERT OR REPLACE INTO windows_hello VALUES (1, ?, ?, ?, ?)",
                        (registration.credential_id, registration.credential_public_key, registration.sign_count,
                         (generation or 0) + 1),
                    )
                elif action == "unlock" and _enabled(enrollment):
                    authentication = webauthn.verify_authentication_response(
                        **expected,
                        credential_public_key=enrollment["public_key"],
                        credential_current_sign_count=enrollment["sign_count"],
                    )
                    if authentication.credential_id != enrollment["credential_id"]:
                        return _error("Windows Hello could not verify this device.", 403)
                    conn.execute("UPDATE windows_hello SET sign_count = ?", (authentication.new_sign_count,))
                else:
                    return _error("The app lock changed. Try again.", 409)
            except (WebAuthnException, ValueError, TypeError, KeyError, IndexError):
                return _error("Windows Hello could not verify this device.", 403)
            enrollment = _enrollment(conn)
        session.clear()
        session["hello_generation"] = enrollment["generation"]
        return jsonify(_status(enrollment))

    @app.post("/api/hello/lock")
    def hello_lock():
        error = _mutation_error()
        if error:
            return error
        with database(write=True) as conn:
            enrollment = _enrollment(conn)
            if _enabled(enrollment) and _unlocked(enrollment):
                conn.execute("UPDATE windows_hello SET generation = generation + 1")
                enrollment = _enrollment(conn)
        with challenge_lock:
            challenges.pop(session.get("hello_client"), None)
        session.clear()
        return jsonify(_status(enrollment))

    @app.post("/api/hello/disable")
    def hello_disable():
        error = _mutation_error()
        if error:
            return error
        with database(write=True) as conn:
            enrollment = _enrollment(conn)
            if not _enabled(enrollment) or not _unlocked(enrollment):
                return _error("Unlock with Windows Hello before turning off the lock.", 423)
            # Keep the generation so older signed sessions stay invalid after a new enrollment.
            conn.execute("UPDATE windows_hello SET credential_id = X'', public_key = X'', sign_count = 0, "
                         "generation = generation + 1")
            enrollment = _enrollment(conn)
        with challenge_lock:
            challenges.pop(session.get("hello_client"), None)
        session.clear()
        return jsonify(_status(enrollment))
