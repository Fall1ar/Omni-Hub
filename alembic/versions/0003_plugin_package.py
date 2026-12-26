"""Store the downloadable plugin package alongside each version."""

import sqlalchemy as sa

from alembic import op

revision = "0003_plugin_package"
down_revision = "0002_plugin_type"
branch_labels = None
depends_on = None


def upgrade() -> None:
    with op.batch_alter_table("plugin_versions") as batch:
        batch.add_column(sa.Column("package", sa.LargeBinary(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("plugin_versions") as batch:
        batch.drop_column("package")
