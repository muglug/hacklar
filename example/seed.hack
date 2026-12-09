namespace App;

use namespace HH\Lib\Vec;
use namespace Hacklar;
use namespace App\Models;

async function seedUsers(Hacklar\Transaction $tx): Awaitable<void> {
    $users = await Models\Users::factory(5)
        ->on($tx)
        ->sequence(...Vec\map(
            Vec\range(10001, 10005),
            $id ==> dict[
                'id' => $id,
                'name' => 'Example '.$id,
                'email' => 'person'.$id.'@example.invalid',
            ],
        ))
        ->make();
    foreach ($users as $user) {
        if (await Models\Users::find($user->id, $tx) is null)
            await $user->save();
    }
}
