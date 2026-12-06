namespace App;

use namespace Lara;
use namespace App\Models;

function userFactory(): Lara\Factory<Models\UsersInsert, Models\UsersRow> {
  return new Lara\Factory(
    $id ==> shape(
      'id' => $id,
      'name' => 'Example '.$id,
      'email' => 'person'.$id.'@example.invalid',
    ),
    ($tx, $row) ==> (new Models\UsersRecords($tx))->create($row),
  );
}

async function seedUsers(Lara\Transaction $tx): Awaitable<void> {
  $factory = userFactory();
  foreach ($factory->make(5, 10001) as $data) {
    if (await Models\Users::find($tx, $data['id']) is null) {
      await (new Models\UsersRecords($tx))->create($data);
    }
  }
}
