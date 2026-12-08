namespace Illuminate\Foundation\Testing;

/**
 * Laravel's RefreshDatabaseState. Laravel also keeps in-memory SQLite PDO
 * handles here so they outlive the application; connections here are
 * built by createApplication() and cannot be handed a new handle, so an
 * in-memory database is migrated for each test instead.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's class can be extended. */
class RefreshDatabaseState {
    // Indicates if the test database has been migrated.
    public static bool $migrated = false;

    // Indicates if a lazy refresh hook has been invoked.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public static bool $lazilyRefreshed = false;
}
