namespace App\Routes;

use type Illuminate\Container\Container;
use type Illuminate\Http\Response;
use type Illuminate\Routing\Router;

function web(Router $router, Container $_services): void {
    $router->get('/up', async $_ ==> Response::json(shape('status' => 'ok')));
}
