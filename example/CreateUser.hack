namespace App;

use namespace HH\Lib\Str;

use namespace Lara;
use namespace App\Models;

final class CreateUser extends Lara\FormRequest<Models\UsersInsert> {
  public function validate(Lara\Request $request): Models\UsersInsert {
    $data = $request->jsonObject();
    $id = $data['id'] ?? null;
    $name = $data['name'] ?? null;
    $email = $data['email'] ?? null;
    if (
      !($id is int) ||
      $id < 1 ||
      !($name is string) ||
      Str\trim($name) === '' ||
      Str\length($name) > 120 ||
      !($email is string) ||
      Str\length($email) > 255 ||
      \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
    ) {
      throw new Lara\HttpError(
        422,
        'Expected a positive integer id, name and valid email',
      );
    }
    return shape('id' => $id, 'name' => $name, 'email' => $email);
  }
}
