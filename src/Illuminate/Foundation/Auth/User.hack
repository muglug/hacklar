namespace Illuminate\Foundation\Auth;

/**
 * Laravel's Foundation\Auth\User: the base Eloquent user model, which
 * authenticates by its key and password attribute and checks abilities
 * through the gate. A generated model extends it when its schema config
 * sets "authenticatable" (bin/models), as generated models carry the
 * typed Model parameters. Laravel's CanResetPassword and MustVerifyEmail
 * traits are not used here: they need the model's notification routing
 * and typed writes of its email_verified_at column, so an application's
 * model adds them with those methods.
 */
abstract class User<TFields, TInsert, TUpdate, TModel, TRelations>
    extends \Illuminate\Database\Eloquent\Model<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >
    implements
        \Illuminate\Contracts\Auth\Authenticatable,
        \Illuminate\Contracts\Auth\Access\Authorizable {
    use \Illuminate\Auth\Authenticatable;
    use \Illuminate\Foundation\Auth\Access\Authorizable;
}
