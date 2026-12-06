namespace Lara;

abstract class FormRequest<+T> {
  public async function validated(Request $request): Awaitable<T> {
    return $this->validate($request);
  }
  abstract public function validate(Request $request): T;
}
