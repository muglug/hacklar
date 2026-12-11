namespace Illuminate\Http\Concerns;

use type Illuminate\Support\Traits\DataKeys;

// Laravel's InteractsWithFlashData: old input and flashing the request's
// input to the session. Laravel's old() also reads a default Model's
// attribute of the key; here the default is returned as given. Uploaded
// files are not flashed.
trait InteractsWithFlashData {
    require class \Illuminate\Http\Request;

    // Retrieve an old input item.
    public function old(?string $key = null, mixed $default = null): mixed {
        $session = $this->session;
        return $session is nonnull
            ? $session->getOldInput($key, $default)
            : $default;
    }

    // Flash the input for the current request to the session.
    public function flash(): void {
        $this->flashInput($this->mergedInput());
    }

    // Flash only some of the input to the session.
    public function flashOnly(DataKeys $keys, arraykey ...$more): void {
        $this->flashInput(
            \Illuminate\Http\Request::onlyInputPaths(
                $this->mergedInput(),
                $keys,
                $more,
            ),
        );
    }

    // Flash only some of the input to the session.
    public function flashExcept(DataKeys $keys, arraykey ...$more): void {
        $input = $this->mergedInput();
        foreach (\Illuminate\Http\Request::keyList($keys, $more) as $key) {
            // After removing the literal key, also remove its nested or
            // numeric alias.
            unset($input[$key]);
            if ($key is string) {
                \Illuminate\Http\Request::removeInputPath(inout $input, $key);
            }
        }
        $this->flashInput($input);
    }

    // Flush all of the old input from the session.
    public function flush(): void {
        $this->flashInput(dict[]);
    }
}
