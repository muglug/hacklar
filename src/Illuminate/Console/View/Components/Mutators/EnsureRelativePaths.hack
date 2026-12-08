namespace Illuminate\Console\View\Components\Mutators;

use namespace HH\Lib\Str;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;

final class EnsureRelativePaths {
    // Ensures the given string only contains paths relative to the
    // application's base path. Laravel asks the app() helper for its
    // path.base binding; here the global container must have the
    // application bound.
    public function apply(string $string): string {
        $container = Container::getInstance();
        if ($container->bound<Application>())
            $string = Str\replace(
                $string,
                $container->make<Application>()->basePath().'/',
                '',
            );
        return $string;
    }
}
