#!/usr/bin/env node
'use strict';
/**
 * Idempotent STAGING catalog seed.
 *
 * Purpose: a fresh/old staging database must contain the master
 * catalog basics a supplier can toggle ON (units, categories with
 * allowed units, brands, products with decode-verified photos),
 * marketplace settings, a commission policy, and the Prayagraj /
 * Bamrauli service area -- without hand-editing the database.
 *
 * Safety (fail closed, checked before any connection):
 *  - BUILDTO_V21_ENV must be exactly "staging" (never local/prod).
 *  - BUILDTO_STAGING_SEED_CONFIRM must be exactly "seed-staging-catalog".
 *  - DATABASE_URL host must be one of the two approved staging/test
 *    hosts from src/config.ts, matching BUILDTO_V21_DATABASE_TARGET,
 *    with sslmode=require|verify-ca|verify-full. The URL is never logged.
 *
 * Idempotency: every row is upserted by its natural key (unit code,
 * category/brand slug, product code, deterministic image id,
 * city code, area city+name, setting key). Re-running creates no
 * duplicates and never overwrites operator-edited settings/commission
 * (create-only) or an existing product's physical identity (only
 * re-activates it). Nothing is deleted.
 */
const STAGING_HOSTS={
 'legacy-staging':'ep-sparkling-sun-b5imzmjj.c-7.us-east-2.aws.neon.tech',
 'default-test':'ep-wispy-shadow-b552l4i6.c-7.us-east-2.aws.neon.tech',
};
const CONFIRM='seed-staging-catalog';

function assertStagingSeedTarget(env){
 if(env.BUILDTO_V21_ENV!=='staging')
  throw new Error('SEED_REFUSED: BUILDTO_V21_ENV must be staging.');
 if(env.BUILDTO_STAGING_SEED_CONFIRM!==CONFIRM)
  throw new Error('SEED_REFUSED: set BUILDTO_STAGING_SEED_CONFIRM='+CONFIRM+' to confirm.');
 let url;
 try{url=new URL(env.DATABASE_URL||'');}catch{throw new Error('SEED_REFUSED: DATABASE_URL invalid.');}
 if(!['postgres:','postgresql:'].includes(url.protocol)||!url.pathname.slice(1))
  throw new Error('SEED_REFUSED: DATABASE_URL invalid.');
 const target=env.BUILDTO_V21_DATABASE_TARGET??'legacy-staging';
 const host=STAGING_HOSTS[target];
 if(!host||url.hostname!==host)
  throw new Error('SEED_REFUSED: database host is not the approved staging target.');
 if(target==='default-test'&&url.pathname!=='/neondb')
  throw new Error('SEED_REFUSED: default-test target must use the neondb database.');
 const ssl=url.searchParams.getAll('sslmode');
 if(ssl.length!==1||!['require','verify-ca','verify-full'].includes(ssl[0])||
    env.NODE_TLS_REJECT_UNAUTHORIZED==='0')
  throw new Error('SEED_REFUSED: encrypted PostgreSQL with verified TLS is mandatory.');
 return {target,host};
}

const UNITS=[
 ['BAG','Bag','COUNT',0],['PIECE','Piece','COUNT',0],['ROD','Rod','COUNT',0],
 ['BUNDLE','Bundle','COUNT',0],['PACK','Pack','COUNT',0],['CAN','Can','COUNT',0],
 ['SET','Set','COUNT',0],['BUCKET','Bucket','COUNT',0],['COIL','Coil','COUNT',0],
 ['ROLL','Roll','COUNT',0],['KG','Kilogram','MASS',3],['TONNE','Metric tonne','MASS',3],
 ['CFT','Cubic foot','VOLUME',3],['CUM','Cubic metre','VOLUME',3],
 ['BRASS','Brass (local volumetric unit)','VOLUME',3],['SQM','Square metre','AREA',3],
 ['SQFT','Square foot','AREA',3],['METRE','Metre','LENGTH',3],
].map(([code,name,dimension,scale])=>({code,name,dimension,scale}));

const catId=n=>'10000000-0000-4000-8000-'+String(n).padStart(12,'0');
const CATEGORIES=[
 [1,'cement-concrete','Cement & Concrete',['BAG','KG','TONNE']],
 [2,'steel-tmt-bars','Steel & TMT Bars',['KG','TONNE','ROD','BUNDLE']],
 [3,'bricks-blocks','Bricks & Blocks',['PIECE','SET']],
 [4,'sand-aggregates','Sand & Aggregates',['CFT','CUM','BRASS','TONNE','KG']],
 [5,'plumbing-pipes','Plumbing & Pipes',['PIECE','METRE','SET']],
 [6,'electrical-wiring','Electrical & Wiring',['COIL','METRE','PIECE','ROLL']],
 [7,'paints-finishes','Paints & Finishes',['CAN','BUCKET','PACK']],
 [8,'tools-hardware','Tools & Hardware',['PIECE','SET','PACK']],
 [9,'waterproofing','Waterproofing',['CAN','BUCKET','KG','ROLL']],
].map(([n,slug,name,units])=>({id:catId(n),slug,name,displayOrder:n,units}));

const BRANDS=[
 ['splyzo-staging-cement','Splyzo Staging Cement'],
 ['splyzo-staging-steel','Splyzo Staging Steel'],
 ['splyzo-staging-blocks','Splyzo Staging Blocks'],
 ['splyzo-staging-aggregates','Splyzo Staging Aggregates'],
 ['splyzo-staging-plumbing','Splyzo Staging Plumbing'],
 ['splyzo-staging-electrical','Splyzo Staging Electrical'],
 ['splyzo-staging-paints','Splyzo Staging Paints'],
].map(([slug,name],i)=>({id:'20000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),slug,name}));

// code, name, category slug, brand slug, hsn, specification, colour
const PRODUCTS=[
 ['STG-CEMENT-OPC53-50KG','OPC 53 Grade Cement 50 kg','cement-concrete','splyzo-staging-cement','2523',{grade:'OPC 53',packKg:50},'#8a8d91'],
 ['STG-CEMENT-PPC-50KG','PPC Cement 50 kg','cement-concrete','splyzo-staging-cement','2523',{grade:'PPC',packKg:50},'#a3a6ab'],
 ['STG-TMT-12MM','TMT Steel Bar 12 mm Fe-550','steel-tmt-bars','splyzo-staging-steel','7214',{diameterMm:12,grade:'Fe-550'},'#6b4f3a'],
 ['STG-TMT-10MM','TMT Steel Bar 10 mm Fe-550','steel-tmt-bars','splyzo-staging-steel','7214',{diameterMm:10,grade:'Fe-550'},'#7a5a42'],
 ['STG-BRICK-RED','Red Clay Brick (standard size)','bricks-blocks','splyzo-staging-blocks','6904',{size:'190x90x90 mm'},'#a44a32'],
 ['STG-BLOCK-AAC','AAC Block 600x200x100 mm','bricks-blocks','splyzo-staging-blocks','6810',{size:'600x200x100 mm'},'#c9c9c9'],
 ['STG-SAND-RIVER','River Sand (washed)','sand-aggregates','splyzo-staging-aggregates','2505',{type:'river, washed'},'#d6c08a'],
 ['STG-AGG-20MM','Stone Aggregate 20 mm','sand-aggregates','splyzo-staging-aggregates','2517',{sizeMm:20},'#7d7d7d'],
 ['STG-PIPE-UPVC-110','uPVC Pipe 110 mm x 3 m','plumbing-pipes','splyzo-staging-plumbing','3917',{diameterMm:110,lengthM:3},'#e8e8e8'],
 ['STG-WIRE-15SQMM','Copper Wire 1.5 sq mm Coil','electrical-wiring','splyzo-staging-electrical','8544',{sizeSqMm:1.5},'#b87333'],
 ['STG-PAINT-EXT-20L','Exterior Paint 20 L','paints-finishes','splyzo-staging-paints','3209',{volumeL:20,use:'exterior'},'#4a7fb5'],
 ['STG-PAINT-PRIMER-10L','Wall Primer 10 L','paints-finishes','splyzo-staging-paints','3209',{volumeL:10,use:'primer'},'#d9d9d9'],
].map(([code,name,categorySlug,brandSlug,hsnCode,specification,colour],i)=>({
 id:'30000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),
 imageId:'40000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),
 code,name,categorySlug,brandSlug,hsnCode,specification,colour,
 description:name+' (staging master catalog seed).',
}));

const SETTINGS_KEY='marketplace.settings.v1';
const COMMISSION_KEY='marketplace.commission.v1';
const CITY={id:'50000000-0000-4000-8000-000000000001',code:'PRAYAGRAJ',
 name:'Prayagraj',stateCode:'UP',countryCode:'IN'};
const AREA={id:'60000000-0000-4000-8000-000000000001',name:'Bamrauli',
 postalCodes:['211012']};

function commissionBps(env){
 const raw=env.BUILDTO_STAGING_COMMISSION_BPS;
 if(raw===undefined||raw==='')return 0; // explicit staging default; admin can change later
 if(!/^[0-9]+$/.test(raw)||Number(raw)>5000)
  throw new Error('SEED_REFUSED: BUILDTO_STAGING_COMMISSION_BPS must be 0-5000.');
 return Number(raw);
}

/** Generate + fully decode/re-encode a labelled PNG. The stored bytes
 * are the sharp output, so decodeVerifiedAt is honest proof, exactly
 * like sanitizeCatalogPhoto. Header-only bytes are never seeded. */
async function seedPhotoBytes(product){
 const sharp=require('sharp');
 const label=product.name.replace(/[<>&"]/g,'');
 const svg=`<svg width="640" height="480" xmlns="http://www.w3.org/2000/svg">`+
  `<rect width="640" height="480" fill="${product.colour}"/>`+
  `<text x="320" y="225" font-family="sans-serif" font-size="30" fill="#ffffff" text-anchor="middle">${label}</text>`+
  `<text x="320" y="270" font-family="sans-serif" font-size="20" fill="#ffffff" text-anchor="middle">Splyzo staging seed</text></svg>`;
 const generated=await sharp(Buffer.from(svg)).png().toBuffer();
 // Full decode + re-encode of the exact bytes we will store.
 return sharp(generated,{failOn:'error'}).png().toBuffer();
}

async function seed(db,env){
 const counts={units:0,categories:0,allowedUnits:0,brands:0,products:0,
  photos:0,settings:0,commission:0,city:0,area:0};
 const photos=new Map();
 for(const product of PRODUCTS)photos.set(product.code,await seedPhotoBytes(product));
 const rateBps=commissionBps(env);
 await db.$transaction(async tx=>{
  for(const unit of UNITS){
   const existing=await tx.unitOfMeasure.findUnique({where:{code:unit.code}});
   if(existing&&existing.dimension!==unit.dimension)
    throw new Error('SEED_REFUSED: unit '+unit.code+' exists with a different dimension.');
   await tx.unitOfMeasure.upsert({where:{code:unit.code},
    create:{...unit,active:true},update:{name:unit.name,scale:unit.scale,active:true}});
   counts.units++;
  }
  const categoryBySlug=new Map();
  for(const category of CATEGORIES){
   const row=await tx.category.upsert({where:{slug:category.slug},
    create:{id:category.id,slug:category.slug,name:category.name,
     displayOrder:category.displayOrder,active:true},
    update:{name:category.name,displayOrder:category.displayOrder,active:true}});
   categoryBySlug.set(category.slug,row.id);counts.categories++;
   for(const unitCode of category.units){
    await tx.categoryAllowedUnit.upsert({
     where:{categoryId_unitCode:{categoryId:row.id,unitCode}},
     create:{categoryId:row.id,unitCode,active:true},update:{active:true}});
    counts.allowedUnits++;
   }
  }
  const brandBySlug=new Map();
  for(const brand of BRANDS){
   const row=await tx.brand.upsert({where:{slug:brand.slug},
    create:brand,update:{name:brand.name}});
   brandBySlug.set(brand.slug,row.id);counts.brands++;
  }
  for(const product of PRODUCTS){
   const existing=await tx.product.findUnique({where:{code:product.code},
    select:{id:true}});
   const row=existing
    ?await tx.product.update({where:{code:product.code},data:{active:true}})
    :await tx.product.create({data:{id:product.id,code:product.code,
      name:product.name,description:product.description,hsnCode:product.hsnCode,
      specification:product.specification,active:true,
      categoryId:categoryBySlug.get(product.categorySlug),
      brandId:brandBySlug.get(product.brandSlug)}});
   counts.products++;
   // Photo: deterministic id, APPROVED + decode-verified (bytes above
   // are sharp decode/re-encode output). Raw SQL so the seed also
   // works before the generated client knows decodeVerifiedAt; if the
   // migration has not run this fails closed instead of seeding a
   // header-only photo.
   await tx.$executeRawUnsafe(
    `INSERT INTO "CatalogImage" ("id","mimeType","bytes","reviewStatus","decodeVerifiedAt")
     VALUES ($1::uuid,'image/png',$2,'APPROVED',now())
     ON CONFLICT ("id") DO UPDATE SET "mimeType"='image/png',"bytes"=EXCLUDED."bytes",
       "reviewStatus"='APPROVED',"decodeVerifiedAt"=now(),
       "uploadedByUserId"=NULL,"uploadedBySupplierId"=NULL,"proposedProductId"=NULL`,
    product.imageId,photos.get(product.code));
   const gallery=await tx.productGalleryImage.findMany({
    where:{productId:row.id},select:{imageId:true,position:true},
    orderBy:{position:'asc'}});
   if(!gallery.some(g=>g.imageId===product.imageId)){
    const used=new Set(gallery.map(g=>g.position));
    let position=0;while(used.has(position))position++;
    if(position>11)throw new Error('SEED_REFUSED: gallery full for '+product.code);
    await tx.productGalleryImage.create({data:{
     productId:row.id,imageId:product.imageId,position}});
   }
   counts.photos++;
  }
  // Settings/commission: create-only, never overwrite operator values.
  const settings=await tx.appSetting.findUnique({where:{key:SETTINGS_KEY}});
  if(!settings){
   await tx.appSetting.create({data:{key:SETTINGS_KEY,version:1,value:{
    schemaVersion:1,codEnabled:true,codLimitPaise:null,supportPhone:null,
    supportWhatsapp:null,acceptDeadlineMinutes:120}}});
   counts.settings=1;
  }
  const commission=await tx.appSetting.findUnique({where:{key:COMMISSION_KEY}});
  if(!commission){
   await tx.appSetting.create({data:{key:COMMISSION_KEY,version:1,value:{
    schemaVersion:1,basis:'NET_MATERIALS',rateBps}}});
   counts.commission=1;
  }
  const city=await tx.city.upsert({where:{code:CITY.code},
   create:{...CITY,active:true},
   update:{name:CITY.name,stateCode:CITY.stateCode,countryCode:CITY.countryCode,active:true}});
  counts.city=1;
  const area=await tx.serviceArea.findFirst({
   where:{cityId:city.id,name:AREA.name}});
  if(area){
   const postalCodes=[...new Set([...(area.postalCodes||[]),...AREA.postalCodes])];
   await tx.serviceArea.update({where:{id:area.id},
    data:{active:true,postalCodes}});
  }else{
   await tx.serviceArea.create({data:{id:AREA.id,cityId:city.id,
    name:AREA.name,postalCodes:AREA.postalCodes,active:true}});
  }
  counts.area=1;
 },{timeout:120000});
 return counts;
}

async function main(){
 const {target}=assertStagingSeedTarget(process.env);
 if(process.argv.includes('--dry-run')){
  process.stdout.write('DRY RUN: staging seed target '+target+' accepted; '+
   UNITS.length+' units, '+CATEGORIES.length+' categories, '+BRANDS.length+
   ' brands, '+PRODUCTS.length+' products/photos, settings, commission, '+
   'Prayagraj/Bamrauli area. No database connection made.\n');
  return;
 }
 const {PrismaClient}=require('../../generated/buildto-v21');
 const db=new PrismaClient({datasources:{db:{url:process.env.DATABASE_URL}}});
 try{
  const counts=await seed(db,process.env);
  process.stdout.write('PASS: staging seed applied ('+target+'): '+
   JSON.stringify(counts)+'\n');
 }finally{await db.$disconnect();}
}
if(require.main===module){
 main().catch(error=>{
  const message=error instanceof Error&&/^SEED_REFUSED/.test(error.message)
   ?error.message:'SEED_FAILED: see secured deployment diagnostics (no URL/secret logged).';
  process.stderr.write(message+'\n');process.exitCode=1;
 });
}
module.exports={assertStagingSeedTarget,commissionBps,UNITS,CATEGORIES,BRANDS,
 PRODUCTS,CITY,AREA,SETTINGS_KEY,COMMISSION_KEY,CONFIRM,seed};
