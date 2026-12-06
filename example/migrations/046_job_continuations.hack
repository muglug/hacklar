namespace App\Migrations;

use namespace Lara;

function m_046_job_continuations(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_job_continuations (id CHAR(64) PRIMARY KEY, owner CHAR(48) NOT NULL)',
    )];
}
