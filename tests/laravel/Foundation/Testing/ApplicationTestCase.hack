namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Illuminate\Foundation\Application;
use type Illuminate\Routing\UrlGenerator;

// The application the Foundation\Testing ports run against: a bare
// application with a URL generator for http://localhost, in the testing
// environment, as Laravel's phpunit.xml sets APP_ENV.
abstract class ApplicationTestCase
    extends \Illuminate\Foundation\Testing\TestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = new Application((string)\sys_get_temp_dir());
        $app->detectEnvironment(() ==> 'testing');
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }
}
