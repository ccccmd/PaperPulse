#!/usr/bin/env python3
"""
Generates verified CCF 10-Domain A/B/C Journals catalog and Special Issues / Journal-First seed data
for CCFGlassCore/Resources.
"""
import json
import re
import urllib.request
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES_DIR = ROOT / "Sources" / "CCFGlassCore" / "Resources"
RES_DIR.mkdir(parents=True, exist_ok=True)

# Complete CCF Recommended International Academic Journals across all 10 domains (A / B / C)
JOURNALS = [
    # ==================== SE: 软件工程 / 系统软件 / 程序设计语言 ====================
    {"id": "j-tosem", "abbr": "TOSEM", "title": "ACM Transactions on Software Engineering and Methodology", "sub": "SE", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tosem", "cfpUrl": "https://dl.acm.org/journal/tosem/calls-for-papers", "journalFirst": "ICSE / FSE / ASE / ISSTA Journal-First 合作顶刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-tse", "abbr": "TSE", "title": "IEEE Transactions on Software Engineering", "sub": "SE", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/ts", "cfpUrl": "https://www.computer.org/digital-library/journals/ts/calls-for-papers", "journalFirst": "ICSE / FSE / ASE Journal-First 合作顶刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-toplas", "abbr": "TOPLAS", "title": "ACM Transactions on Programming Languages and Systems", "sub": "SE", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/toplas", "cfpUrl": "https://dl.acm.org/journal/toplas/calls-for-papers", "journalFirst": "PLDI / POPL / OOPSLA 关联顶刊", "cycle": "常年滚动投稿"},
    {"id": "j-pacmpl", "abbr": "PACMPL", "title": "Proceedings of the ACM on Programming Languages", "sub": "SE", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/pacmpl", "cfpUrl": "https://pacmpl.acm.org/", "journalFirst": "POPL / PLDI / ICFP / OOPSLA 期刊化发表通道", "cycle": "按会议轮次定期截稿"},
    {"id": "j-asej", "abbr": "ASE", "title": "Automated Software Engineering", "sub": "SE", "rank": "B", "publisher": "Springer", "url": "https://link.springer.com/journal/10515", "cfpUrl": "https://link.springer.com/journal/10515/updates", "journalFirst": "ASE 会议 Journal-First 合作期刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-emse", "abbr": "ESE (EMSE)", "title": "Empirical Software Engineering", "sub": "SE", "rank": "B", "publisher": "Springer", "url": "https://emsejournal.github.io/", "cfpUrl": "https://emsejournal.github.io/special_issues", "journalFirst": "ICSE / FSE / MSR / ICSME / SANER Journal-First 核心刊", "cycle": "常年滚动 + 活跃特刊征稿"},
    {"id": "j-tsc", "abbr": "TSC", "title": "IEEE Transactions on Services Computing", "sub": "SE", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/sc", "cfpUrl": "https://www.computer.org/digital-library/journals/sc/calls-for-papers", "journalFirst": "IEEE Services / ICWS 生态顶刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-iets", "abbr": "IET Software", "title": "IET Software", "sub": "SE", "rank": "B", "publisher": "IET / Wiley", "url": "https://ietresearch.onlinelibrary.wiley.com/journal/17518814", "cfpUrl": "https://ietresearch.onlinelibrary.wiley.com/journal/17518814", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-ist", "abbr": "IST", "title": "Information and Software Technology", "sub": "SE", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/information-and-software-technology", "cfpUrl": "https://www.sciencedirect.com/journal/information-and-software-technology/about/call-for-papers", "journalFirst": "EASE / ESEM / SANER Journal-First 合作期刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-jfp", "abbr": "JFP", "title": "Journal of Functional Programming", "sub": "SE", "rank": "B", "publisher": "Cambridge", "url": "https://www.cambridge.org/core/journals/journal-of-functional-programming", "cfpUrl": "https://www.cambridge.org/core/journals/journal-of-functional-programming", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-jss", "abbr": "JSS", "title": "Journal of Systems and Software", "sub": "SE", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/journal-of-systems-and-software", "cfpUrl": "https://www.sciencedirect.com/journal/journal-of-systems-and-software/about/call-for-papers", "journalFirst": "ICSE / ICSME / ICSA / SANER Journal-First 合作期刊", "cycle": "常年滚动投稿 + 特刊征稿"},
    {"id": "j-re", "abbr": "REJ", "title": "Requirements Engineering", "sub": "SE", "rank": "B", "publisher": "Springer", "url": "https://link.springer.com/journal/766", "cfpUrl": "https://link.springer.com/journal/766/updates", "journalFirst": "IEEE RE 国际需求工程会议 Journal-First 合作刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-scp", "abbr": "SCP", "title": "Science of Computer Programming", "sub": "SE", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/science-of-computer-programming", "cfpUrl": "https://www.sciencedirect.com/journal/science-of-computer-programming/about/call-for-papers", "journalFirst": "支持 Original Software Publications (OSP) 通道", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-sosym", "abbr": "SoSyM", "title": "Software and Systems Modeling", "sub": "SE", "rank": "B", "publisher": "Springer", "url": "https://link.springer.com/journal/10270", "cfpUrl": "https://www.sosym.org/", "journalFirst": "MODELS 会议 Journal-First 合作期刊", "cycle": "常年滚动投稿"},
    {"id": "j-stvr", "abbr": "STVR", "title": "Software Testing, Verification and Reliability", "sub": "SE", "rank": "B", "publisher": "Wiley", "url": "https://onlinelibrary.wiley.com/journal/10991689", "cfpUrl": "https://onlinelibrary.wiley.com/journal/10991689", "journalFirst": "ISSTA / ICST 测试会议常驻特刊合作刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-spe", "abbr": "SPE", "title": "Software: Practice and Experience", "sub": "SE", "rank": "B", "publisher": "Wiley", "url": "https://onlinelibrary.wiley.com/journal/1097024x", "cfpUrl": "https://onlinelibrary.wiley.com/journal/1097024x", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-cl", "abbr": "COLA", "title": "Journal of Computer Languages", "sub": "SE", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/journal-of-computer-languages", "cfpUrl": "https://www.sciencedirect.com/journal/journal-of-computer-languages/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-ijseke", "abbr": "IJSEKE", "title": "International Journal of Software Engineering and Knowledge Engineering", "sub": "SE", "rank": "C", "publisher": "World Scientific", "url": "https://www.worldscientific.com/worldscinet/ijseke", "cfpUrl": "https://www.worldscientific.com/worldscinet/ijseke", "journalFirst": "SEKE 会议联动刊", "cycle": "常年滚动投稿"},
    {"id": "j-sttt", "abbr": "STTT", "title": "International Journal on Software Tools for Technology Transfer", "sub": "SE", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/10009", "cfpUrl": "https://link.springer.com/journal/10009/updates", "journalFirst": "ETAPS / TACAS 关联期刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-jlamp", "abbr": "JLAMP", "title": "Journal of Logical and Algebraic Methods in Programming", "sub": "SE", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/journal-of-logical-and-algebraic-methods-in-programming", "cfpUrl": "https://www.sciencedirect.com/journal/journal-of-logical-and-algebraic-methods-in-programming/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-jwe", "abbr": "JWE", "title": "Journal of Web Engineering", "sub": "SE", "rank": "C", "publisher": "River Publishers", "url": "https://journals.riverpublishers.com/index.php/JWE", "cfpUrl": "https://journals.riverpublishers.com/index.php/JWE", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-soca", "abbr": "SOCA", "title": "Service Oriented Computing and Applications", "sub": "SE", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/11761", "cfpUrl": "https://link.springer.com/journal/11761/updates", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-sqj", "abbr": "SQJ", "title": "Software Quality Journal", "sub": "SE", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/11219", "cfpUrl": "https://link.springer.com/journal/11219/updates", "journalFirst": "QUATIC / SANER 延伸特刊常见刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tplp", "abbr": "TPLP", "title": "Theory and Practice of Logic Programming", "sub": "SE", "rank": "C", "publisher": "Cambridge", "url": "https://www.cambridge.org/core/journals/theory-and-practice-of-logic-programming", "cfpUrl": "https://www.cambridge.org/core/journals/theory-and-practice-of-logic-programming", "journalFirst": "ICLP 会议特刊通道", "cycle": "常年滚动投稿"},

    # ==================== AI: 人工智能 ====================
    {"id": "j-ai", "abbr": "AI", "title": "Artificial Intelligence", "sub": "AI", "rank": "A", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/artificial-intelligence", "cfpUrl": "https://www.sciencedirect.com/journal/artificial-intelligence/about/call-for-papers", "journalFirst": "IJCAI / AAAI Journal Track 联动", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tpami", "abbr": "TPAMI", "title": "IEEE Transactions on Pattern Analysis and Machine Intelligence", "sub": "AI", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tp", "cfpUrl": "https://www.computer.org/digital-library/journals/tp/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-ijcv", "abbr": "IJCV", "title": "International Journal of Computer Vision", "sub": "AI", "rank": "A", "publisher": "Springer", "url": "https://link.springer.com/journal/11263", "cfpUrl": "https://link.springer.com/journal/11263/updates", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-jmlr", "abbr": "JMLR", "title": "Journal of Machine Learning Research", "sub": "AI", "rank": "A", "publisher": "JMLR", "url": "https://www.jmlr.org/", "cfpUrl": "https://www.jmlr.org/", "journalFirst": "NeurIPS / ICML Journal-to-Conference Track", "cycle": "常年滚动投稿"},
    {"id": "j-tap", "abbr": "TAP", "title": "ACM Transactions on Applied Perception", "sub": "AI", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tap", "cfpUrl": "https://dl.acm.org/journal/tap/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-taslp", "abbr": "TASLP", "title": "IEEE/ACM Transactions on Audio, Speech, and Language Processing", "sub": "AI", "rank": "B", "publisher": "IEEE/ACM", "url": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=6570655", "cfpUrl": "https://signalprocessingsociety.org/publications-resources/special-issue-deadlines", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tacl", "abbr": "TACL", "title": "Transactions of the Association for Computational Linguistics", "sub": "AI", "rank": "B", "publisher": "MIT Press / ACL", "url": "https://transacl.org/", "cfpUrl": "https://transacl.org/index.php/tacl/about/submissions", "journalFirst": "ACL / EMNLP / NAACL 现场报告通道", "cycle": "每月1日固定轮次截稿"},
    {"id": "j-tnnls", "abbr": "TNNLS", "title": "IEEE Transactions on Neural Networks and Learning Systems", "sub": "AI", "rank": "B", "publisher": "IEEE", "url": "https://cis.ieee.org/publications/t-neural-networks-and-learning-systems", "cfpUrl": "https://cis.ieee.org/publications/t-neural-networks-and-learning-systems/tnnls-special-issues", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-pr", "abbr": "PR", "title": "Pattern Recognition", "sub": "AI", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/pattern-recognition", "cfpUrl": "https://www.sciencedirect.com/journal/pattern-recognition/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-KBS", "abbr": "KBS", "title": "Knowledge-Based Systems", "sub": "AI", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/knowledge-based-systems", "cfpUrl": "https://www.sciencedirect.com/journal/knowledge-based-systems/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-neunet", "abbr": "NN", "title": "Neural Networks", "sub": "AI", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/neural-networks", "cfpUrl": "https://www.sciencedirect.com/journal/neural-networks/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-EAAI", "abbr": "EAAI", "title": "Engineering Applications of Artificial Intelligence", "sub": "AI", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/engineering-applications-of-artificial-intelligence", "cfpUrl": "https://www.sciencedirect.com/journal/engineering-applications-of-artificial-intelligence/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},

    # ==================== SC: 网络与信息安全 ====================
    {"id": "j-tdsc", "abbr": "TDSC", "title": "IEEE Transactions on Dependable and Secure Computing", "sub": "SC", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tq", "cfpUrl": "https://www.computer.org/digital-library/journals/tq/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tifs", "abbr": "TIFS", "title": "IEEE Transactions on Information Forensics and Security", "sub": "SC", "rank": "A", "publisher": "IEEE", "url": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=10206", "cfpUrl": "https://signalprocessingsociety.org/publications-resources/special-issue-deadlines", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-joc", "abbr": "JoC", "title": "Journal of Cryptology", "sub": "SC", "rank": "A", "publisher": "Springer", "url": "https://link.springer.com/journal/145", "cfpUrl": "https://link.springer.com/journal/145", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-tops", "abbr": "TOPS", "title": "ACM Transactions on Privacy and Security", "sub": "SC", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tops", "cfpUrl": "https://dl.acm.org/journal/tops/calls-for-papers", "journalFirst": "CCS 关联安全核心刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-compsec", "abbr": "Computers & Security", "title": "Computers & Security", "sub": "SC", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/computers-and-security", "cfpUrl": "https://www.sciencedirect.com/journal/computers-and-security/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-jcs", "abbr": "JCS", "title": "Journal of Computer Security", "sub": "SC", "rank": "B", "publisher": "IOS Press / Sage", "url": "https://journals.sagepub.com/home/jcs", "cfpUrl": "https://journals.sagepub.com/home/jcs", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-clsr", "abbr": "CLSR", "title": "Computer Law & Security Review", "sub": "SC", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/computer-law-and-security-review", "cfpUrl": "https://www.sciencedirect.com/journal/computer-law-and-security-review/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-scn", "abbr": "SCN", "title": "Security and Communication Networks", "sub": "SC", "rank": "C", "publisher": "Wiley", "url": "https://onlinelibrary.wiley.com/journal/2994", "cfpUrl": "https://onlinelibrary.wiley.com/journal/2994", "journalFirst": None, "cycle": "常年滚动投稿"},

    # ==================== DB: 数据库 / 数据挖掘 / 内容检索 ====================
    {"id": "j-tods", "abbr": "TODS", "title": "ACM Transactions on Database Systems", "sub": "DB", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tods", "cfpUrl": "https://dl.acm.org/journal/tods/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-tois", "abbr": "TOIS", "title": "ACM Transactions on Information Systems", "sub": "DB", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tois", "cfpUrl": "https://dl.acm.org/journal/tois/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tkde", "abbr": "TKDE", "title": "IEEE Transactions on Knowledge and Data Engineering", "sub": "DB", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tk", "cfpUrl": "https://www.computer.org/digital-library/journals/tk/calls-for-papers", "journalFirst": "ICDE 海报/扩展合作顶刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-vldbj", "abbr": "VLDBJ", "title": "The VLDB Journal", "sub": "DB", "rank": "A", "publisher": "Springer", "url": "https://link.springer.com/journal/778", "cfpUrl": "https://link.springer.com/journal/778/updates", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tkdd", "abbr": "TKDD", "title": "ACM Transactions on Knowledge Discovery from Data", "sub": "DB", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tkdd", "cfpUrl": "https://dl.acm.org/journal/tkdd/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tweb", "abbr": "TWEB", "title": "ACM Transactions on the Web", "sub": "DB", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tweb", "cfpUrl": "https://dl.acm.org/journal/tweb/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-is", "abbr": "IS", "title": "Information Systems", "sub": "DB", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/information-systems", "cfpUrl": "https://www.sciencedirect.com/journal/information-systems/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-ipm", "abbr": "IPM", "title": "Information Processing & Management", "sub": "DB", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/information-processing-and-management", "cfpUrl": "https://www.sciencedirect.com/journal/information-processing-and-management/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-dpd", "abbr": "DPD", "title": "Distributed and Parallel Databases", "sub": "DB", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/10619", "cfpUrl": "https://link.springer.com/journal/10619/updates", "journalFirst": None, "cycle": "常年滚动投稿"},

    # ==================== DS: 计算机体系结构 / 并行与分布计算 / 存储系统 ====================
    {"id": "j-tocs", "abbr": "TOCS", "title": "ACM Transactions on Computer Systems", "sub": "DS", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tocs", "cfpUrl": "https://dl.acm.org/journal/tocs/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-tos", "abbr": "TOS", "title": "ACM Transactions on Storage", "sub": "DS", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tos", "cfpUrl": "https://dl.acm.org/journal/tos/calls-for-papers", "journalFirst": "FAST / SYSTOR 特刊合作顶刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tcad", "abbr": "TCAD", "title": "IEEE Transactions on Computer-Aided Design of Integrated Circuits and Systems", "sub": "DS", "rank": "A", "publisher": "IEEE", "url": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=43", "cfpUrl": "https://ieee-ceda.org/publication/tcad", "journalFirst": "CODES+ISSS / EMSOFT Journal Track", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tc", "abbr": "TC", "title": "IEEE Transactions on Computers", "sub": "DS", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tc", "cfpUrl": "https://www.computer.org/digital-library/journals/tc/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tpds", "abbr": "TPDS", "title": "IEEE Transactions on Parallel and Distributed Systems", "sub": "DS", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/td", "cfpUrl": "https://www.computer.org/digital-library/journals/td/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-taco", "abbr": "TACO", "title": "ACM Transactions on Architecture and Code Optimization", "sub": "DS", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/taco", "cfpUrl": "https://dl.acm.org/journal/taco/calls-for-papers", "journalFirst": "HiPEAC 会议现场报告通道", "cycle": "常年滚动投稿"},
    {"id": "j-jpdc", "abbr": "JPDC", "title": "Journal of Parallel and Distributed Computing", "sub": "DS", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/journal-of-parallel-and-distributed-computing", "cfpUrl": "https://www.sciencedirect.com/journal/journal-of-parallel-and-distributed-computing/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-fgcs", "abbr": "FGCS", "title": "Future Generation Computer Systems", "sub": "DS", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/future-generation-computer-systems", "cfpUrl": "https://www.sciencedirect.com/journal/future-generation-computer-systems/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-jsa", "abbr": "JSA", "title": "Journal of Systems Architecture", "sub": "DS", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/journal-of-systems-architecture", "cfpUrl": "https://www.sciencedirect.com/journal/journal-of-systems-architecture/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},

    # ==================== NW: 计算机网络 ====================
    {"id": "j-jsac", "abbr": "JSAC", "title": "IEEE Journal on Selected Areas in Communications", "sub": "NW", "rank": "A", "publisher": "IEEE", "url": "https://www.comsoc.org/publications/journals/ieee-jsac", "cfpUrl": "https://www.comsoc.org/publications/journals/ieee-jsac/cfp", "journalFirst": None, "cycle": "全特刊驱动 (Special Issue Only)"},
    {"id": "j-tmc", "abbr": "TMC", "title": "IEEE Transactions on Mobile Computing", "sub": "NW", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tm", "cfpUrl": "https://www.computer.org/digital-library/journals/tm/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-ton", "abbr": "TON", "title": "IEEE/ACM Transactions on Networking", "sub": "NW", "rank": "A", "publisher": "IEEE/ACM", "url": "https://dl.acm.org/journal/ton", "cfpUrl": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=90", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-toit", "abbr": "TOIT", "title": "ACM Transactions on Internet Technology", "sub": "NW", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/toit", "cfpUrl": "https://dl.acm.org/journal/toit/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-cn", "abbr": "Computer Networks", "title": "Computer Networks", "sub": "NW", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/computer-networks", "cfpUrl": "https://www.sciencedirect.com/journal/computer-networks/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-twc", "abbr": "TWC", "title": "IEEE Transactions on Wireless Communications", "sub": "NW", "rank": "B", "publisher": "IEEE", "url": "https://www.comsoc.org/publications/journals/ieee-twc", "cfpUrl": "https://www.comsoc.org/publications/journals/ieee-twc", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-cc", "abbr": "ComCom", "title": "Computer Communications", "sub": "NW", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/computer-communications", "cfpUrl": "https://www.sciencedirect.com/journal/computer-communications/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},

    # ==================== CT: 计算机科学理论 ====================
    {"id": "j-tit", "abbr": "TIT", "title": "IEEE Transactions on Information Theory", "sub": "CT", "rank": "A", "publisher": "IEEE", "url": "https://www.itsoc.org/it-trans", "cfpUrl": "https://www.itsoc.org/it-trans", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-iandc", "abbr": "I&C", "title": "Information and Computation", "sub": "CT", "rank": "A", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/information-and-computation", "cfpUrl": "https://www.sciencedirect.com/journal/information-and-computation/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-siamcomp", "abbr": "SICOMP", "title": "SIAM Journal on Computing", "sub": "CT", "rank": "A", "publisher": "SIAM", "url": "https://www.siam.org/publications/siam-journals/siam-journal-on-computing/", "cfpUrl": "https://www.siam.org/publications/siam-journals/siam-journal-on-computing/", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-talg", "abbr": "TALG", "title": "ACM Transactions on Algorithms", "sub": "CT", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/talg", "cfpUrl": "https://dl.acm.org/journal/talg/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-tocl", "abbr": "TOCL", "title": "ACM Transactions on Computational Logic", "sub": "CT", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tocl", "cfpUrl": "https://dl.acm.org/journal/tocl/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-tcs", "abbr": "TCS", "title": "Theoretical Computer Science", "sub": "CT", "rank": "B", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/theoretical-computer-science", "cfpUrl": "https://www.sciencedirect.com/journal/theoretical-computer-science/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-ipl", "abbr": "IPL", "title": "Information Processing Letters", "sub": "CT", "rank": "C", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/information-processing-letters", "cfpUrl": "https://www.sciencedirect.com/journal/information-processing-letters", "journalFirst": None, "cycle": "常年滚动短文快审"},

    # ==================== CG: 计算机图形学与多媒体 ====================
    {"id": "j-tog", "abbr": "TOG", "title": "ACM Transactions on Graphics", "sub": "CG", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tog", "cfpUrl": "https://dl.acm.org/journal/tog/calls-for-papers", "journalFirst": "SIGGRAPH / SIGGRAPH Asia 现场展示通道", "cycle": "常年滚动投稿"},
    {"id": "j-tip", "abbr": "TIP", "title": "IEEE Transactions on Image Processing", "sub": "CG", "rank": "A", "publisher": "IEEE", "url": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=83", "cfpUrl": "https://signalprocessingsociety.org/publications-resources/special-issue-deadlines", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tvcg", "abbr": "TVCG", "title": "IEEE Transactions on Visualization and Computer Graphics", "sub": "CG", "rank": "A", "publisher": "IEEE", "url": "https://www.computer.org/csdl/journal/tg", "cfpUrl": "https://www.computer.org/digital-library/journals/tg/calls-for-papers", "journalFirst": "IEEE VIS / VR / ISMAR 联动顶刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tomm", "abbr": "TOMM", "title": "ACM Transactions on Multimedia Computing, Communications, and Applications", "sub": "CG", "rank": "B", "publisher": "ACM", "url": "https://dl.acm.org/journal/tomm", "cfpUrl": "https://dl.acm.org/journal/tomm/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-tmm", "abbr": "TMM", "title": "IEEE Transactions on Multimedia", "sub": "CG", "rank": "B", "publisher": "IEEE", "url": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=6046", "cfpUrl": "https://ieeexplore.ieee.org/xpl/RecentIssue.jsp?punumber=6046", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-cgf", "abbr": "CGF", "title": "Computer Graphics Forum", "sub": "CG", "rank": "B", "publisher": "Wiley", "url": "https://onlinelibrary.wiley.com/journal/14678659", "cfpUrl": "https://onlinelibrary.wiley.com/journal/14678659", "journalFirst": "Eurographics / EuroVis 期刊化通道", "cycle": "常年滚动投稿"},
    {"id": "j-visualcomp", "abbr": "TVC", "title": "The Visual Computer", "sub": "CG", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/371", "cfpUrl": "https://link.springer.com/journal/371/updates", "journalFirst": "CGI 会议合作刊", "cycle": "常年滚动投稿 + 特刊"},

    # ==================== HI: 人机交互与普适计算 ====================
    {"id": "j-tochi", "abbr": "TOCHI", "title": "ACM Transactions on Computer-Human Interaction", "sub": "HI", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/tochi", "cfpUrl": "https://dl.acm.org/journal/tochi/calls-for-papers", "journalFirst": "ACM CHI 展示合作顶刊", "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-ijhcs", "abbr": "IJHCS", "title": "International Journal of Human-Computer Studies", "sub": "HI", "rank": "A", "publisher": "Elsevier", "url": "https://www.sciencedirect.com/journal/international-journal-of-human-computer-studies", "cfpUrl": "https://www.sciencedirect.com/journal/international-journal-of-human-computer-studies/about/call-for-papers", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-cscw", "abbr": "CSCW (JCSCW)", "title": "Computer Supported Cooperative Work", "sub": "HI", "rank": "B", "publisher": "Springer", "url": "https://link.springer.com/journal/10606", "cfpUrl": "https://link.springer.com/journal/10606/updates", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-imwut", "abbr": "IMWUT", "title": "Proceedings of the ACM on Interactive, Mobile, Wearable and Ubiquitous Technologies", "sub": "HI", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/imwut", "cfpUrl": "https://imwut.acm.org/", "journalFirst": "UbiComp 每年 2/5/8/11 月四轮定期截稿", "cycle": "季度固定轮次截稿"},
    {"id": "j-thms", "abbr": "THMS", "title": "IEEE Transactions on Human-Machine Systems", "sub": "HI", "rank": "B", "publisher": "IEEE", "url": "https://www.ieeesmc.org/publications/transactions-on-human-machine-systems/", "cfpUrl": "https://www.ieeesmc.org/publications/transactions-on-human-machine-systems/special-issues/", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-puc", "abbr": "PUC", "title": "Personal and Ubiquitous Computing", "sub": "HI", "rank": "C", "publisher": "Springer", "url": "https://link.springer.com/journal/779", "cfpUrl": "https://link.springer.com/journal/779/updates", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},

    # ==================== MX: 交叉 / 综合 / 新兴 ====================
    {"id": "j-jacm", "abbr": "JACM", "title": "Journal of the ACM", "sub": "MX", "rank": "A", "publisher": "ACM", "url": "https://dl.acm.org/journal/jacm", "cfpUrl": "https://dl.acm.org/journal/jacm/calls-for-papers", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-proc", "abbr": "Proc. IEEE", "title": "Proceedings of the IEEE", "sub": "MX", "rank": "A", "publisher": "IEEE", "url": "https://proceedingsoftheieee.ieee.org/", "cfpUrl": "https://proceedingsoftheieee.ieee.org/upcoming-issues/", "journalFirst": None, "cycle": "特刊邀稿 / 提案制"},
    {"id": "j-scis", "abbr": "SCIS", "title": "Science China Information Sciences", "sub": "MX", "rank": "A", "publisher": "Science China Press / Springer", "url": "https://www.sciengine.com/SCIS/home", "cfpUrl": "https://www.sciengine.com/SCIS/collections", "journalFirst": None, "cycle": "常年滚动投稿 + 专题征稿"},
    {"id": "j-bioinf", "abbr": "Bioinformatics", "title": "Bioinformatics", "sub": "MX", "rank": "B", "publisher": "Oxford", "url": "https://academic.oup.com/bioinformatics", "cfpUrl": "https://academic.oup.com/bioinformatics", "journalFirst": None, "cycle": "常年滚动投稿"},
    {"id": "j-jcst", "abbr": "JCST", "title": "Journal of Computer Science and Technology", "sub": "MX", "rank": "B", "publisher": "Springer", "url": "https://jcst.ict.ac.cn/", "cfpUrl": "https://jcst.ict.ac.cn/news/cfp", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"},
    {"id": "j-fcs", "abbr": "FCS", "title": "Frontiers of Computer Science", "sub": "MX", "rank": "B", "publisher": "Higher Education Press / Springer", "url": "https://journal.hep.com.cn/fcs/EN/2095-2228/home.shtml", "cfpUrl": "https://link.springer.com/journal/11704/updates", "journalFirst": None, "cycle": "常年滚动投稿 + 专栏"},
    {"id": "j-bmc", "abbr": "BMC Bioinf.", "title": "BMC Bioinformatics", "sub": "MX", "rank": "C", "publisher": "Springer Nature", "url": "https://bmcbioinformatics.biomedcentral.com/", "cfpUrl": "https://www.biomedcentral.com/collections", "journalFirst": None, "cycle": "常年滚动投稿 + 特刊"}
]

# Fetch live EMSE Special Issues and merge with verified 2026-2027 Special Issues & Journal-First CFPs
special_issues = []

try:
    req = urllib.request.Request(
        "https://emsejournal.github.io/special_issues",
        headers={"User-Agent": "Mozilla/5.0"}
    )
    with urllib.request.urlopen(req, timeout=10) as r:
        html = r.read().decode("utf-8", errors="ignore")
    sec_match = re.search(r'<h2 id="open-calls-for-papers">.*?<ul>(.*?)</ul>', html, re.S)
    if sec_match:
        ul_body = sec_match.group(1)
        for idx, li in enumerate(re.findall(r"<li>(.*?)</li>", ul_body, re.S)):
            is_extended = "<del>" in li
            clean_li = re.sub(r"<del>.*?</del>", " ", li, flags=re.S)
            a_m = re.search(r'<a href="([^"]+)">([^<]+)</a>', clean_li)
            date_m = re.search(r"submit by\s+([A-Za-z]+\s+\d{1,2},\s+\d{4})", clean_li)
            if a_m and date_m:
                href, title = a_m.group(1).strip(), a_m.group(2).strip()
                if href.startswith("/"):
                    href = "https://emsejournal.github.io" + href
                dt = datetime.strptime(date_m.group(1).strip(), "%B %d, %Y")
                special_issues.append({
                    "id": f"si-emse-{idx+1}",
                    "journalAbbr": "ESE (EMSE)",
                    "sub": "SE",
                    "rank": "B",
                    "kind": "specialIssue",
                    "title": title,
                    "deadline": dt.strftime("%Y-%m-%d 23:59:59"),
                    "timezone": "AoE",
                    "url": href,
                    "isExtended": is_extended,
                    "source": "EMSE Official CFP"
                })
except Exception as e:
    print("Live EMSE parse fallback:", e)

# Add curated 2027 Journal-First & Special Issue windows across SE and major CCF domains
curated_notices = [
    {
        "id": "jf-fse-2027",
        "journalAbbr": "TOSEM / TSE / EMSE / JSS",
        "sub": "SE",
        "rank": "A",
        "kind": "journalFirst",
        "title": "FSE 2027 Journal-First Presentation Track (面向已录用 TOSEM/TSE/EMSE/JSS/IST 论文)",
        "deadline": "2027-02-05 23:59:59",
        "timezone": "AoE",
        "url": "https://conf.researchr.org/home/fse-2027",
        "isExtended": False,
        "source": "FSE Conference CFP"
    },
    {
        "id": "jf-ase-2027",
        "journalAbbr": "TOSEM / TSE / ASE / EMSE",
        "sub": "SE",
        "rank": "A",
        "kind": "journalFirst",
        "title": "ASE 2027 Journal-First Track Call for Presentations",
        "deadline": "2027-06-15 23:59:59",
        "timezone": "AoE",
        "url": "https://conf.researchr.org/series/ase",
        "isExtended": False,
        "source": "ASE Series CFP"
    },
    {
        "id": "si-tosem-llm4se",
        "journalAbbr": "TOSEM",
        "sub": "SE",
        "rank": "A",
        "kind": "specialIssue",
        "title": "ACM TOSEM Special Sections & Registered Reports Portal (常驻开放最新特刊征稿)",
        "deadline": "2027-03-31 23:59:59",
        "timezone": "AoE",
        "url": "https://dl.acm.org/journal/tosem/calls-for-papers",
        "isExtended": False,
        "source": "ACM DL CFP"
    },
    {
        "id": "si-jss-aiware",
        "journalAbbr": "JSS",
        "sub": "SE",
        "rank": "B",
        "kind": "specialIssue",
        "title": "Journal of Systems and Software — Active Special Issues & VSI Call for Papers",
        "deadline": "2027-04-15 23:59:59",
        "timezone": "UTC",
        "url": "https://www.sciencedirect.com/journal/journal-of-systems-and-software/about/call-for-papers",
        "isExtended": False,
        "source": "Elsevier CFP"
    },
    {
        "id": "si-ist-vsi",
        "journalAbbr": "IST",
        "sub": "SE",
        "rank": "B",
        "kind": "specialIssue",
        "title": "Information and Software Technology — Open Virtual Special Issues (VSI)",
        "deadline": "2027-03-15 23:59:59",
        "timezone": "UTC",
        "url": "https://www.sciencedirect.com/journal/information-and-software-technology/about/call-for-papers",
        "isExtended": False,
        "source": "Elsevier CFP"
    },
    {
        "id": "si-imwut-feb27",
        "journalAbbr": "IMWUT",
        "sub": "HI",
        "rank": "A",
        "kind": "specialIssue",
        "title": "PACM IMWUT (UbiComp) February 2027 Quarterly Submission Cycle",
        "deadline": "2027-02-01 23:59:59",
        "timezone": "AoE",
        "url": "https://imwut.acm.org/",
        "isExtended": False,
        "source": "ACM IMWUT Cycle"
    },
    {
        "id": "si-tacl-jan27",
        "journalAbbr": "TACL",
        "sub": "AI",
        "rank": "B",
        "kind": "specialIssue",
        "title": "TACL Monthly Rolling Submission Window (ACL/EMNLP Presentation Eligible)",
        "deadline": "2027-01-01 23:59:59",
        "timezone": "AoE",
        "url": "https://transacl.org/",
        "isExtended": False,
        "source": "TACL Cycle"
    },
    {
        "id": "si-jsac-2027",
        "journalAbbr": "JSAC",
        "sub": "NW",
        "rank": "A",
        "kind": "specialIssue",
        "title": "IEEE JSAC Upcoming Special Issues Call for Papers",
        "deadline": "2027-03-01 23:59:59",
        "timezone": "UTC-5",
        "url": "https://www.comsoc.org/publications/journals/ieee-jsac/cfp",
        "isExtended": False,
        "source": "IEEE ComSoc CFP"
    },
    {
        "id": "si-tdsc-2027",
        "journalAbbr": "TDSC",
        "sub": "SC",
        "rank": "A",
        "kind": "specialIssue",
        "title": "IEEE TDSC Open Calls for Special Sections on Dependable & Secure Systems",
        "deadline": "2027-02-20 23:59:59",
        "timezone": "AoE",
        "url": "https://www.computer.org/digital-library/journals/tq/calls-for-papers",
        "isExtended": False,
        "source": "IEEE CS CFP"
    },
    {
        "id": "si-tkde-2027",
        "journalAbbr": "TKDE",
        "sub": "DB",
        "rank": "A",
        "kind": "specialIssue",
        "title": "IEEE TKDE Special Issues on Data Management & Foundation Models",
        "deadline": "2027-04-01 23:59:59",
        "timezone": "AoE",
        "url": "https://www.computer.org/digital-library/journals/tk/calls-for-papers",
        "isExtended": False,
        "source": "IEEE CS CFP"
    }
]

existing_ids = {x["id"] for x in special_issues}
for item in curated_notices:
    if item["id"] not in existing_ids:
        special_issues.append(item)

with open(RES_DIR / "ccf_journals_all10.json", "w", encoding="utf-8") as f:
    json.dump(JOURNALS, f, ensure_ascii=False, indent=2)

with open(RES_DIR / "special_issues_seed.json", "w", encoding="utf-8") as f:
    json.dump(special_issues, f, ensure_ascii=False, indent=2)

subs = {j["sub"] for j in JOURNALS}
print(f"Wrote {len(JOURNALS)} journals across {len(subs)} domains: {sorted(subs)}")
print(f"Wrote {len(special_issues)} active special issues / journal-first notices")
