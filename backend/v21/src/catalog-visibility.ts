import type {Prisma,PrismaClient} from '../../generated/buildto-v21';
// Active ancestry is determined from actual active roots, not merely the
// immediate category. The database enforces an acyclic category graph.
export async function activeCategoryIds(db:Pick<PrismaClient,'$queryRaw'>,root?:string):Promise<string[]>{
 const rows=await db.$queryRaw<{id:string}[]>`
 WITH RECURSIVE visible(id,parent_id) AS (
  SELECT id,"parentId" FROM "Category" WHERE active AND "parentId" IS NULL
  UNION ALL SELECT c.id,c."parentId" FROM "Category" c JOIN visible v ON c."parentId"=v.id WHERE c.active
 ), selected(id) AS (
  SELECT id FROM visible WHERE id=${root??null}::uuid
  UNION ALL SELECT v.id FROM visible v JOIN selected s ON v.parent_id=s.id
 )
 SELECT id FROM visible WHERE ${root??null}::uuid IS NULL
 UNION ALL SELECT id FROM selected`;
 return rows.map(r=>r.id);
}
export function visibleProductWhere(ids:string[]):Prisma.ProductWhereInput{
 return {active:true,categoryId:{in:ids},OR:[{familyId:null},{family:{is:{active:true}}}]};
}
