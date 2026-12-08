namespace Illuminate\Foundation\Http\Middleware;

// Laravel's deprecated name for PreventRequestsDuringMaintenance.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's maintenance middleware. */
class CheckForMaintenanceMode extends PreventRequestsDuringMaintenance {}
