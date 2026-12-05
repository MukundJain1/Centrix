import json
import firebase_admin
from firebase_admin import auth as fb_auth, credentials

from .config import settings
from .errors import ApiError

_initialized = False


def _ensure_firebase() -> None:
    global _initialized
    if _initialized or firebase_admin._apps:
        _initialized = True
        return
    if not settings.firebase_credentials_json:
        raise ApiError(503, "FIREBASE_NOT_CONFIGURED", "Firebase auth is not configured on the server.")
    cred_dict = json.loads(settings.firebase_credentials_json)
    firebase_admin.initialize_app(credentials.Certificate(cred_dict))
    _initialized = True


def verify_firebase_phone_token(id_token: str) -> str:
    """Verifies a Firebase ID token and returns the verified E.164 phone number."""
    _ensure_firebase()
    try:
        decoded = fb_auth.verify_id_token(id_token)
    except Exception:
        raise ApiError(401, "INVALID_FIREBASE_TOKEN", "Phone verification failed. Please try again.")

    phone = decoded.get("phone_number")
    if not phone:
        raise ApiError(400, "NO_PHONE_IN_TOKEN", "Verified token does not contain a phone number.")
    return phone