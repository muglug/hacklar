namespace Illuminate\Foundation\Http\Middleware\Concerns;

use namespace HH\Lib\Str;

/**
 * Laravel's ExcludesPaths. Laravel's default getExcludedPaths() reads
 * $this->except; a Hack trait cannot read a property it does not declare,
 * so the using class implements it.
 */
trait ExcludesPaths {
    // Whether the request has a URI that should be excluded.
    protected function inExceptArray(\Illuminate\Http\Request $request): bool {
        foreach ($this->getExcludedPaths() as $except) {
            if ($except !== '/') $except = Str\trim($except, '/');
            if ($request->fullUrlIs($except) || $request->is($except))
                return true;
        }
        return false;
    }

    // The URIs that should be excluded.
    abstract public function getExcludedPaths(): vec<string>;
}
