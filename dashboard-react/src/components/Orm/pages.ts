/** The pages of Operational Risk. Issues is shared with Compliance: one list for every issue. */
export const ORM_PAGES=[{page:'orm',label:'Overview',icon:'home'},{page:'events',label:'Loss events',icon:'bolt'},{page:'kri',label:'KRIs',icon:'reports'},{page:'bnm',label:'BNM reports',icon:'upload'},{page:'rcsa',label:'RCSA',icon:'shield'},{page:'projects',label:'Projects',icon:'grid'},{page:'bra',label:'Business risk',icon:'library'},{page:'issues',label:'Issues',icon:'alert'}];
export const isOrmPage=(p:string)=>p!=='issues'&&ORM_PAGES.some(x=>x.page===p);
