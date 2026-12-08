namespace HackCompat\Foundation;

use type Illuminate\Contracts\Config\Repository;
use type Illuminate\Foundation\Application;

/**
 * The links storage:link and storage:unlink manage. Laravel reads
 * config('filesystems.links'); configuration is typed per service here,
 * so a bound configuration repository is used only when one exists.
 */
abstract final class StorageLinks {
    public static function configured(
        Application $app,
        ?dict<string, string> $links,
    ): dict<string, string> {
        if ($app->bound<Repository>()) {
            $configured = $app->make<Repository>()->get('filesystems.links');
            if ($configured is KeyedContainer<_, _>) {
                $result = dict[];
                foreach ($configured as $link => $target) {
                    if ($link is string && $target is string)
                        $result[$link] = $target;
                }
                return $result;
            }
        }
        return $links ??
            dict[
                $app->publicPath('storage') => $app->storagePath('app/public'),
            ];
    }
}
