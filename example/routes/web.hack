namespace App\Routes;

use type Hacklar\Container\Container;
use type Hacklar\Http\Response;
use type Hacklar\Routing\Router;

function web(Router $router, Container $_services): void {
    $router->get('/up', async $_ ==> Response::json(shape('status' => 'ok')));
}
