namespace Lara;

abstract class FormRequest<+T> {
  abstract public function validate(Request $request): T;
}
