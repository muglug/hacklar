namespace Illuminate\Routing\Matching;

use namespace HH\Lib\C;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Route;

final class MethodValidator implements ValidatorInterface {
    public function matches(Route $route, Request $request): bool {
        $method = $request->method();
        return C\any($route->methods(), $verb ==> $verb === $method);
    }
}
