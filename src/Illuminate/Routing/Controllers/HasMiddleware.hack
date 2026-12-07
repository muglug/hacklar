namespace Illuminate\Routing\Controllers;

interface HasMiddleware {
    public static function middleware(): vec<ControllerMiddlewareDefinition>;
}
