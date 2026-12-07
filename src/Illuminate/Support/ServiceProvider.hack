namespace Illuminate\Support;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Foundation\Application;

<<__ConsistentConstruct>>
abstract class ServiceProvider {
    private vec<(function(): void)> $bootingCallbacks = vec[];
    private vec<(function(): void)> $bootedCallbacks = vec[];

    public function __construct(protected Application $app) {}

    public function isDeferred(): bool {
        return $this is DeferrableProvider;
    }

    public function when(): vec<class<nonnull>> {
        return vec[];
    }

    public function register(): void {}

    public function boot(): void {}

    public function booting((function(): void) $callback): void {
        $this->bootingCallbacks[] = $callback;
    }

    public function booted((function(): void) $callback): void {
        $this->bootedCallbacks[] = $callback;
    }

    public function callBootingCallbacks(): void {
        for ($i = 0; $i < C\count($this->bootingCallbacks); $i++) {
            $callback = $this->bootingCallbacks[$i];
            $callback();
        }
    }

    public function callBootedCallbacks(): void {
        for ($i = 0; $i < C\count($this->bootedCallbacks); $i++) {
            $callback = $this->bootedCallbacks[$i];
            $callback();
        }
    }
}
