<<file: __EnableUnstableFeatures('recursive_case_types')>>

namespace Illuminate\Contracts\Routing;

use type Illuminate\Http\Request;
use type Illuminate\Routing\{Router, SignedUrlExpiration};

case type UrlQueryValue = null
    | bool
    | int
    | float
    | string
    | vec<UrlQueryValue>
    | dict<arraykey, UrlQueryValue>;
type UrlQuery = dict<arraykey, UrlQueryValue>;
case type UrlControllerAction = string | (classname<nonnull>, string);

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for URL generation. */
interface UrlGenerator {
    public function current(Request $request): string;
    public static function previous(
        Request $request,
        ?string $fallback = null,
    ): string;
    public function to(
        string $path,
        vec<string> $extra = vec[],
        ?bool $secure = null,
    ): string;
    public function secure(
        string $path,
        vec<string> $parameters = vec[],
    ): string;
    public function asset(string $path, ?bool $secure = null): string;
    public function query(
        string $path,
        UrlQuery $query = dict[],
        vec<string> $extra = vec[],
        ?bool $secure = null,
    ): string;
    public function route(
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string;
    public function signedRoute(
        Router $router,
        string $name,
        dict<string, string> $parameters = dict[],
        ?SignedUrlExpiration $expiration = null,
        bool $absolute = true,
        dict<string, string> $query = dict[],
    ): string;
    public function temporarySignedRoute(
        Router $router,
        string $name,
        SignedUrlExpiration $expiration,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string;
    public function action(
        Router $router,
        UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string;
    public function getRootControllerNamespace(): string;
    public function setRootControllerNamespace(string $rootNamespace): this;
}
