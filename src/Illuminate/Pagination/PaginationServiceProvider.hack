namespace Illuminate\Pagination;

use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Pagination\PaginationServiceProvider. Laravel's
 * register() points PaginationState at the container's request; here
 * Application::runWithRequest() runs each request inside
 * PaginationState::resolveUsing(), an implicit context, so there is
 * nothing to register. Laravel's boot()
 * registers and publishes its Blade pagination templates under
 * pagination::; views are XHP, and the paginators render their own links.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class PaginationServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {}
}
