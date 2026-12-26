from supabase import Client, ClientOptions, create_client

from app.core.config import settings


def _options() -> ClientOptions:
    return ClientOptions(
        postgrest_client_timeout=settings.SUPABASE_TIMEOUT_SECONDS,
        auto_refresh_token=False,
        persist_session=False,
    )


# Service-role client.
#
# This is the ONLY client the API uses for database access. It bypasses Row Level Security,
# so every route must authorise the caller itself (see app/core/security.py).
# Never expose this key to the Flutter app.
supabase_admin: Client = create_client(
    settings.SUPABASE_URL, settings.SUPABASE_SERVICE_KEY, _options()
)


def new_anon_client() -> Client:
    """Return a brand-new anon-key client.

    supabase-py clients remember the last signed-in session, so a single shared client would
    leak one user's session into other users' requests. Create one per sign-up / sign-in call
    and throw it away afterwards.
    """
    return create_client(settings.SUPABASE_URL, settings.SUPABASE_KEY, _options())
