namespace Illuminate\Foundation\Bootstrap;

use namespace HH\Lib\Str;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Env;

/**
 * Laravel's LoadEnvironmentVariables: loads the application's .env file
 * (or .env.{APP_ENV}, or .env.{--env} on the console) into the process
 * environment with Env::load, which stands in for phpdotenv's safeLoad:
 * a missing file is skipped and variables already set are kept. An
 * invalid file is reported on stderr and exits, as in Laravel.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's bootstrapper is extensible. */
class LoadEnvironmentVariables extends \Hacklar\Bootstrapper {
    // Bootstrap the given application.
    <<__Override>>
    public function bootstrap(Application $app): void {
        if ($app->configurationIsCached()) return;

        $this->checkForSpecificEnvironmentFile($app);

        try {
            Env::load($app->environmentFilePath());
        } catch (\HH\InvariantException $e) {
            $this->writeErrorAndDie($e);
        }
    }

    // Detect if a custom environment file matching the APP_ENV exists.
    protected function checkForSpecificEnvironmentFile(Application $app): void {
        if ($app->runningInConsole()) {
            $argv = \HH\global_get('argv');
            $args = vec[];
            if ($argv is Traversable<_>)
                foreach ($argv as $arg)
                    $args[] = (string)$arg;
            $environment = (new \Illuminate\Foundation\EnvironmentDetector())
                ->detect(() ==> '', $args);
            if (
                $environment !== '' &&
                $this->setEnvironmentFilePath(
                    $app,
                    $app->environmentFile().'.'.$environment,
                )
            ) return;
        }

        $environment = \getenv('APP_ENV');
        if (!($environment is string) || $environment === '') return;

        $this->setEnvironmentFilePath(
            $app,
            $app->environmentFile().'.'.$environment,
        );
    }

    // Load a custom environment file.
    protected function setEnvironmentFilePath(
        Application $app,
        string $file,
    ): bool {
        if (\is_file(Str\trim_right($app->environmentPath(), '/').'/'.$file)) {
            $app->loadEnvironmentFrom($file);
            return true;
        }
        return false;
    }

    // Write the error information to the screen and exit.
    protected function writeErrorAndDie(\Throwable $e): noreturn {
        \file_put_contents(
            'php://stderr',
            "The environment file is invalid!\n".$e->getMessage()."\n",
        );
        \http_response_code(500);
        exit(1);
    }
}
