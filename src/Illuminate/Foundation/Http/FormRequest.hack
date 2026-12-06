namespace Illuminate\Foundation\Http;
abstract class FormRequest<+T> {
  public async function validated(
    \Illuminate\Http\Request $request,
  ): Awaitable<T> {
    return $this->validate($request);
  }
  abstract public function validate(\Illuminate\Http\Request $request): T;
}
