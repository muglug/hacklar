namespace Illuminate\Routing;

use type Illuminate\Contracts\Container\Container;
use type Illuminate\Http\{Request, Response};

// Renders an exception a pipe or the destination threw.
type PipelineExceptionRenderer = (function(
    Request,
    \Throwable,
): Awaitable<Response>);

/**
 * Laravel's routing pipeline: an exception thrown by a middleware or the
 * route is rendered to a response where it is caught, so the middleware
 * around it sees a response (to save the session, count a throttled
 * attempt, add headers), with the exception attached as the response's
 * exception. Laravel resolves the exception handler from the
 * container; here the application passes its handler's renderer, and
 * without one the exception is rethrown. Responses are typed, so
 * handleCarry() has no Responsable to convert.
 */
final class Pipeline extends \Illuminate\Pipeline\Pipeline<Request, Response> {
    public function __construct(
        ?Container $container = null,
        private ?PipelineExceptionRenderer $renderer = null,
    ) {
        parent::__construct($container);
    }

    // Handle the given exception.
    <<__Override>>
    protected async function handleException(
        Request $passable,
        \Throwable $e,
    ): Awaitable<Response> {
        $render = $this->renderer;
        if ($render is null) throw $e;
        return (await $render($passable, $e))->withException($e);
    }
}
