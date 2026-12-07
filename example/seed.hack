namespace App;

use namespace Hacklar;
use namespace App\Models;

function userFactory(): \Illuminate\Database\Eloquent\Factories\Factory<
    Models\UsersInsert,
    Models\UsersRow,
> {
    return new \Illuminate\Database\Eloquent\Factories\Factory(
        $id ==> shape(
            'id' => $id,
            'name' => 'Example '.$id,
            'email' => 'person'.$id.'@example.invalid',
        ),
        ($tx, $row) ==> (new Models\UsersRecords($tx))->create($row),
    );
}

async function seedUsers(Hacklar\Transaction $tx): Awaitable<void> {
    $factory = userFactory();
    foreach ($factory->make(5, 10001) as $data) {
        if (await Models\Users::find($tx, $data['id']) is null) {
            await (new Models\UsersRecords($tx))->create($data);
        }
    }
}
