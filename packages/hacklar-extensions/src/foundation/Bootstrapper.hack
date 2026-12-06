namespace Hacklar;

use type \Illuminate\Foundation\Application;

<<__ConsistentConstruct>>
abstract class Bootstrapper {
    public function __construct() {}

    abstract public function bootstrap(Application $app): void;
}
