namespace App;

use namespace Lara;
use namespace App\Models;

final class CreateUser extends Lara\FormRequest<Models\UsersInsert> {
  public function __construct(private ?Lara\Executor $db = null) {}
  <<__Override>>
  public async function validated(
    Lara\Request $request,
  ): Awaitable<Models\UsersInsert> {
    $value = $this->validate($request);
    $db = $this->db;
    if ($db is nonnull) {
      $validation = new Lara\Validation(dict[]);
      await $validation->presence(
        $db,
        'email',
        'users',
        'email',
        $value['email'],
        false,
      );
      await $validation->presence(
        $db,
        'id',
        'users',
        'id',
        $value['id'],
        false,
      );
      $validation->check();
    }
    return $value;
  }
  public function validate(Lara\Request $request): Models\UsersInsert {
    $data = $request->input();
    $id = $data['id'] ?? null;
    if ($request->isForm() && $id is string && (string)(int)$id === $id)
      $data['id'] = (int)$id;
    $validation = new Lara\Validation($data);
    $validation->field('id', vec[Lara\Validation::positiveInteger()]);
    $validation->field('name', vec[Lara\Validation::text(120)]);
    $validation->field(
      'email',
      vec[Lara\Validation::text(255), Lara\Validation::email()],
    );
    $validation->check();
    return shape(
      'id' => ($data['id'] ?? null) as int,
      'name' => ($data['name'] ?? null) as string,
      'email' => ($data['email'] ?? null) as string,
    );
  }
}
