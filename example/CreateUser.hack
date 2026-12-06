namespace App;

use namespace Hacklar;
use namespace App\Models;

final class CreateUser
    extends \Illuminate\Foundation\Http\FormRequest<Models\UsersInsert> {
    public function __construct(private ?Hacklar\Executor $db = null) {}
    <<__Override>>
    protected async function getValidatedData(
        \Illuminate\Http\Request $request,
    ): Awaitable<Models\UsersInsert> {
        $value = $this->validate($request);
        $db = $this->db;
        if ($db is nonnull) {
            $validation = new \Illuminate\Validation\Validator(dict[]);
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
    public function validate(
        \Illuminate\Http\Request $request,
    ): Models\UsersInsert {
        $data = $request->input();
        $id = $data['id'] ?? null;
        if ($request->isForm() && $id is string && (string)(int)$id === $id)
            $data['id'] = (int)$id;
        $validation = new \Illuminate\Validation\Validator($data);
        $validation->field('id', vec[
            \Illuminate\Validation\Validator::required(),
            \Illuminate\Validation\Validator::positiveInteger(),
        ]);
        $validation->field('name', vec[
            \Illuminate\Validation\Validator::required(),
            \Illuminate\Validation\Validator::text(120),
        ]);
        $validation->field(
            'email',
            vec[
                \Illuminate\Validation\Validator::required(),
                \Illuminate\Validation\Validator::text(255),
                \Illuminate\Validation\Validator::email(),
            ],
        );
        $validation->check();
        return shape(
            'id' => (int)($data['id'] ?? null),
            'name' => ($data['name'] ?? null) as string,
            'email' => ($data['email'] ?? null) as string,
        );
    }
}
