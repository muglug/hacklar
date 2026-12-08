namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{Str, Vec};

/**
 * Laravel's list of the application's model names, from the files
 * directly in app/Models (or app/ without it). Models are .hack files
 * here. The application path is the container's application's, as
 * Laravel's app_path() reads it.
 */
trait FindsAvailableModels {
    // Get a list of possible model names.
    protected function findAvailableModels(): vec<string> {
        $app = \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Foundation\Application>();
        $modelPath =
            \is_dir($app->path('Models')) ? $app->path('Models') : $app->path();

        return Vec\sort(Vec\map(
            Vec\filter(
                (new \Illuminate\Filesystem\Filesystem())->files($modelPath),
                $file ==> Str\ends_with($file->getFilename(), '.hack'),
            ),
            $file ==> Str\strip_suffix($file->getFilename(), '.hack'),
        ));
    }
}
