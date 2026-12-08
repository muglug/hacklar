namespace App;

/**
 * The example users factory. Faker is not available, so the definition
 * numbers each user from a counter.
 */
final class UsersFactory
    extends \Illuminate\Database\Eloquent\Factories\Factory<Models\Users> {
    private static int $next = 0;

    <<__Override>>
    public function definition(): dict<string, mixed> {
        self::$next++;
        $id = self::$next;
        return dict[
            'id' => $id,
            'name' => 'Example '.$id,
            'email' => 'person'.$id.'@example.invalid',
        ];
    }

    <<__Override>>
    public function modelName(): class<Models\Users> {
        return Models\Users::class;
    }
}
