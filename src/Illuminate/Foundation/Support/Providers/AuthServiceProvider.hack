namespace Illuminate\Foundation\Support\Providers;

use type HackCompat\Auth\Policy;
use type Illuminate\Support\Facades\Gate;

/**
 * Laravel's application AuthServiceProvider: registers the policies the
 * subclass maps, by class name, on the Gate facade's gate while the
 * application boots. Policies are Policy objects rather than class names,
 * as Hack cannot build a policy from its name.
 */
/* HAKANA_IGNORE[UnusedClass] Applications extend it. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend it with their policies. */
class AuthServiceProvider extends \Illuminate\Support\ServiceProvider {
    // The policy mappings for the application.
    protected dict<classname<mixed>, Policy<mixed>> $policies = dict[];

    // Register the application's policies.
    <<__Override>>
    public function register(): void {
        $this->booting(() ==> {
            $this->registerPolicies();
        });
    }

    // Register the application's policies.
    public function registerPolicies(): void {
        foreach ($this->policies() as $model => $policy)
            Gate::policy($model, $policy);
    }

    // Get the policies defined on the provider.
    public function policies(): dict<classname<mixed>, Policy<mixed>> {
        return $this->policies;
    }
}
