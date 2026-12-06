namespace App\Migrations;
use namespace Lara;
function m_021_feature_values(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_features ADD COLUMN contents MEDIUMTEXT',
        ),
    ];
}
