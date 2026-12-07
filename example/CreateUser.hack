namespace App;

use namespace Hacklar;
use namespace App\Models;

final class CreateUser
    extends \Hacklar\Foundation\Http\FormRequest<Models\UsersInsert> {
    public function __construct(private ?Hacklar\Executor $db = null) {}
    <<__Override>>
    protected async function getValidatedData(
        \Hacklar\Http\Request $request,
    ): Awaitable<Models\UsersInsert> {
        $value = $this->validate($request);
        $db = $this->db;
        if ($db is nonnull) {
            $validation = new \Hacklar\Validation\Validator(dict[]);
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
    <<__Override>>
    public function validationData(
        \Hacklar\Http\Request $request,
    ): dict<arraykey, mixed> {
        $data = $request->input();
        $id = $data['id'] ?? null;
        if ($request->isForm() && $id is string && (string)(int)$id === $id)
            $data['id'] = (int)$id;
        return $data;
    }

    <<__Override>>
    public function validate(
        \Hacklar\Http\Request $request,
    ): Models\UsersInsert {
        $validation = $this->getValidatorInstance($request);
        $validation->field('id', vec[
            \Hacklar\Validation\Validator::required(),
            \Hacklar\Validation\Validator::positiveInteger(),
        ]);
        $validation->field('name', vec[
            \Hacklar\Validation\Validator::required(),
            \Hacklar\Validation\Validator::text(120),
        ]);
        $validation->field(
            'email',
            vec[
                \Hacklar\Validation\Validator::required(),
                \Hacklar\Validation\Validator::text(255),
                \Hacklar\Validation\Validator::email(),
            ],
        );
        $data = $validation->validated();
        return shape(
            'id' => (int)($data['id'] ?? null),
            'name' => ($data['name'] ?? null) as string,
            'email' => ($data['email'] ?? null) as string,
        );
    }
}
