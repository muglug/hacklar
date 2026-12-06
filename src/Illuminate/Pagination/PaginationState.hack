namespace Illuminate\Pagination;

use type Illuminate\Http\Request;

abstract final class PaginationState extends \HH\MemoAgnosticImplicitContext {
    const type TData = Request;
    const ctx CRun = [defaults];

    public static function request(): ?Request {
        return parent::get();
    }

    public static function resolveUsing<T>(
        Request $request,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return parent::runWithAsync($request, $callback);
    }
}
