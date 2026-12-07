namespace Illuminate\Support\Traits;

// Calls the callback with this instance, then returns the instance.
// Laravel's argumentless form returns a HigherOrderTapProxy built on
// __call, so the callback is required here.
trait Tappable {
    public function tap((function(this): mixed) $callback): this {
        $callback($this);
        return $this;
    }
}
