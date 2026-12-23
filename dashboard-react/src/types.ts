export type ViewMode = 'data' | 'cards' | 'intelligence';
export type WidgetSize = 'compact' | 'wide' | 'full';
export type ModuleKey = 'regulatory' | 'gap' | 'remediation' | 'cet' | 'reminders' | 'ai' | 'reports';
export interface Widget { widget_key: string; size: WidgetSize }
export interface CatalogWidget { widget_key: string; name: string; module_key?: string; allowed_sizes?: WidgetSize[] }
export interface SavedLayout { id: string; name: string; is_default?: boolean }
export interface DashboardFilters { period_days?: number; business_unit?: string }
export interface DashboardMetrics {
 regulatory_total?: number; regulatory_pending?: number;
 gap_total?: number; gap_compliant?: number; gap_partial?: number; gap_non_compliant?: number; gap_pending?: number;
 actions_open?: number; actions_closed?: number; actions_overdue?: number;
 evidence_pending?: number; pending_decisions?: number;
 cet_total?: number; cet_reviewed?: number; cet_ineffective?: number; cet_score?: number
}
export interface TrendPoint { month: string; findings: number; actions: number; closed?: number }
export interface DashboardData {
 metrics?: DashboardMetrics; trend?: TrendPoint[]; catalog?: CatalogWidget[]; generated_at?: string;
 items?: Widget[]; layouts?: SavedLayout[]; active_layout?: SavedLayout | null;
 filters?: DashboardFilters; loadError?: boolean
}
export interface LinkClause { id?: string; clause_number?: string; clause_title?: string; document_title?: string; classification?: string; page_start?: number }
export interface LinkFinding { id?: string; regulatory_clause_id?: string; finding_summary?: string; status?: string; outcome?: string; ai_proposed_outcome?: string }
export interface Relationship { clause: LinkClause; finding: LinkFinding }

export interface RegulatoryDocumentSummary {
 id?: string; title?: string; document_code?: string; clause_count?: number; pending_review_count?: number;
 review_status?: string; is_test_data?: boolean
}
export interface RemediationSummary {
 id?: string; action_title?: string; status?: string; priority?: string; severity?: string;
 due_date?: string; revised_due_date?: string; owner_business_unit?: string
}
export interface DashboardProps {
 overview?: import('react').ReactNode;
 embedded?: boolean;
 businessUnits?: {id?:string;name:string}[];
 regulatoryDocuments?: RegulatoryDocumentSummary[];
 remediationActions?: RemediationSummary[];
 onSignOut?: () => void;
 initialView?: ViewMode;
 previewMode?: boolean;
 data: DashboardData;
 relationships: Relationship[];
 relationshipError?: string;
 scopeBusinessUnit?: string;
 permissions: string[];
 roleLabel: string;
 onNavigate: (page: ModuleKey) => void;
 onRefresh: () => Promise<void>;
 onSave: (payload: {name:string;is_default:boolean;items:Widget[];filters:DashboardFilters}) => Promise<void>;
 onChangeLayout: (layoutId: string | null) => Promise<void>;
 onApplyFilters: (filters: DashboardFilters) => Promise<void>;
}
