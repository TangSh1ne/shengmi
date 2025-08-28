#!/bin/bash

# 🚀 云端菜谱数据库自动部署脚本
# 适合算法工程师的一键部署方案
# 作者：省心菜谱助手团队

set -e  # 遇到错误立即退出

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 打印带颜色的消息
print_message() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')] $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}[WARNING] $1${NC}"
}

print_error() {
    echo -e "${RED}[ERROR] $1${NC}"
}

print_info() {
    echo -e "${BLUE}[INFO] $1${NC}"
}

# 显示横幅
show_banner() {
    echo -e "${GREEN}"
    cat << "EOF"
╔══════════════════════════════════════════════════════════════════╗
║                                                                  ║
║            🍳 省米菜谱助手 - 云端数据库自动部署 🍳                ║
║                                                                  ║
║                        一键部署脚本 v1.0                         ║
║                                                                  ║
╚══════════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}"
}

# 检查是否为root用户
check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_error "此脚本需要root权限运行"
        print_info "请使用: sudo bash auto_deploy.sh"
        exit 1
    fi
}

# 检查操作系统
check_os() {
    if [[ ! -f /etc/os-release ]]; then
        print_error "无法确定操作系统版本"
        exit 1
    fi
    
    . /etc/os-release
    
    if [[ $ID != "ubuntu" ]]; then
        print_warning "此脚本为Ubuntu优化，在其他系统上可能需要调整"
        read -p "是否继续? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 1
        fi
    fi
    
    print_message "检测到操作系统: $PRETTY_NAME"
}

# 收集用户配置
collect_config() {
    print_message "开始收集配置信息..."
    echo
    
    # 数据库密码
    while true; do
        read -s -p "请设置数据库密码 (至少8位): " DB_PASSWORD
        echo
        if [[ ${#DB_PASSWORD} -ge 8 ]]; then
            break
        else
            print_warning "密码长度至少8位，请重新输入"
        fi
    done
    
    # API密钥
    print_info "如果您有DashScope API密钥，请输入（用于AI图片生成）："
    read -p "DashScope API Key (可选，直接回车跳过): " DASHSCOPE_API_KEY
    
    # 域名或IP
    print_info "请输入您的域名或服务器公网IP："
    read -p "域名/IP (用于Nginx配置): " SERVER_NAME
    
    if [[ -z "$SERVER_NAME" ]]; then
        # 自动获取公网IP
        SERVER_NAME=$(curl -s ifconfig.me || curl -s ipinfo.io/ip || echo "localhost")
        print_info "自动检测到IP: $SERVER_NAME"
    fi
    
    # 确认配置
    echo
    print_message "配置确认："
    echo "数据库密码: [已设置]"
    echo "DashScope API Key: ${DASHSCOPE_API_KEY:-[未设置]}"
    echo "服务器地址: $SERVER_NAME"
    echo
    
    read -p "确认配置无误? (Y/n): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Nn]$ ]]; then
        print_info "请重新运行脚本设置配置"
        exit 0
    fi
}

# 更新系统
update_system() {
    print_message "更新系统..."
    apt update -y
    apt upgrade -y
    print_message "系统更新完成"
}

# 安装基础工具
install_basic_tools() {
    print_message "安装基础工具..."
    apt install -y \
        wget \
        curl \
        vim \
        git \
        unzip \
        software-properties-common \
        apt-transport-https \
        ca-certificates \
        gnupg \
        lsb-release \
        htop \
        tree \
        jq
    print_message "基础工具安装完成"
}

# 安装Python环境
install_python() {
    print_message "安装Python环境..."
    
    # 安装Python 3.9
    apt install -y python3.9 python3.9-pip python3.9-venv python3.9-dev
    
    # 设置Python别名
    if ! grep -q "alias python=python3.9" ~/.bashrc; then
        echo "alias python=python3.9" >> ~/.bashrc
        echo "alias pip=pip3" >> ~/.bashrc
    fi
    
    # 创建软链接
    ln -sf /usr/bin/python3.9 /usr/bin/python
    ln -sf /usr/bin/pip3 /usr/bin/pip
    
    # 验证安装
    python --version
    pip --version
    
    print_message "Python环境安装完成"
}

# 安装PostgreSQL
install_postgresql() {
    print_message "安装PostgreSQL数据库..."
    
    # 安装PostgreSQL
    apt install -y postgresql postgresql-contrib
    
    # 启动并设置开机自启
    systemctl start postgresql
    systemctl enable postgresql
    
    # 设置postgres用户密码
    sudo -u postgres psql -c "ALTER USER postgres PASSWORD '$DB_PASSWORD';"
    
    # 创建菜谱数据库
    sudo -u postgres createdb recipe_db
    
    # 配置PostgreSQL允许远程连接
    PG_VERSION=$(sudo -u postgres psql -c "SHOW server_version;" | grep -oP '\d+\.\d+' | head -1)
    PG_CONFIG_DIR="/etc/postgresql/$PG_VERSION/main"
    
    # 修改postgresql.conf
    sed -i "s/#listen_addresses = 'localhost'/listen_addresses = '*'/" "$PG_CONFIG_DIR/postgresql.conf"
    
    # 修改pg_hba.conf
    echo "host all all 0.0.0.0/0 md5" >> "$PG_CONFIG_DIR/pg_hba.conf"
    
    # 重启PostgreSQL
    systemctl restart postgresql
    
    print_message "PostgreSQL安装配置完成"
}

# 配置防火墙
setup_firewall() {
    print_message "配置防火墙..."
    
    # 启用UFW
    ufw --force enable
    
    # 允许SSH
    ufw allow 22/tcp
    
    # 允许HTTP/HTTPS
    ufw allow 80/tcp
    ufw allow 443/tcp
    
    # 允许应用端口
    ufw allow 8000/tcp
    ufw allow 8001/tcp
    
    # 允许PostgreSQL (仅本地)
    ufw allow from 127.0.0.1 to any port 5432
    
    print_message "防火墙配置完成"
}

# 创建应用目录和用户
setup_app_environment() {
    print_message "设置应用环境..."
    
    # 创建应用目录
    mkdir -p /opt/recipe_app
    cd /opt/recipe_app
    
    # 创建Python虚拟环境
    python -m venv venv
    source venv/bin/activate
    
    # 升级pip
    pip install --upgrade pip
    
    print_message "应用环境设置完成"
}

# 创建应用文件
create_app_files() {
    print_message "创建应用文件..."
    
    cd /opt/recipe_app
    
    # 创建requirements.txt
    cat > requirements.txt << 'EOF'
fastapi==0.104.1
uvicorn[standard]==0.24.0
sqlalchemy==2.0.23
psycopg2-binary==2.9.9
pydantic==2.5.0
python-dotenv==1.0.0
python-jose[cryptography]==3.3.0
passlib[bcrypt]==1.7.4
python-multipart==0.0.6
aiofiles==23.2.1
httpx==0.25.2
requests==2.31.0
dashscope==1.14.1
Pillow==10.1.0
EOF
    
    # 创建环境配置文件
    cat > .env << EOF
# 环境配置
ENVIRONMENT=production
DEBUG=false

# 服务配置
HOST=0.0.0.0
PORT=8000

# 数据库配置
DB_TYPE=postgresql
DB_HOST=localhost
DB_PORT=5432
DB_NAME=recipe_db
DB_USER=postgres
DB_PASSWORD=$DB_PASSWORD

# API密钥
DASHSCOPE_API_KEY=$DASHSCOPE_API_KEY

# 百度搜索配置
BAIDU_SEARCH_USER_ID=10007667
BAIDU_SEARCH_API_KEY=031a5bdfe12d6860d5f166950cd14478

# 安全配置
ALLOWED_HOSTS=localhost,127.0.0.1,$SERVER_NAME
CORS_ORIGINS=*
EOF
    
    # 创建简化版主应用
    cat > app.py << 'EOF'
#!/usr/bin/env python3
# -*- coding: utf-8 -*-

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from datetime import datetime
import os
from dotenv import load_dotenv

# 加载环境变量
load_dotenv()

# 创建FastAPI应用
app = FastAPI(
    title="云端菜谱数据库API",
    description="省心菜谱助手 - 云端数据库服务",
    version="1.0.0"
)

# 中间件配置
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# 根路径
@app.get("/")
async def root():
    return {
        "message": "云端菜谱数据库服务运行正常",
        "service": "Recipe Database API",
        "version": "1.0.0",
        "status": "running",
        "timestamp": datetime.utcnow(),
        "endpoints": {
            "API文档": "/docs",
            "健康检查": "/health",
            "系统信息": "/info"
        }
    }

# 健康检查
@app.get("/health")
async def health_check():
    try:
        # 简单的数据库连接测试
        import psycopg2
        conn = psycopg2.connect(
            host=os.getenv("DB_HOST", "localhost"),
            database=os.getenv("DB_NAME", "recipe_db"),
            user=os.getenv("DB_USER", "postgres"),
            password=os.getenv("DB_PASSWORD")
        )
        conn.close()
        
        return {
            "status": "healthy",
            "database": "connected",
            "timestamp": datetime.utcnow()
        }
    except Exception as e:
        raise HTTPException(status_code=503, detail=f"数据库连接失败: {str(e)}")

# 系统信息
@app.get("/info")
async def system_info():
    return {
        "environment": os.getenv("ENVIRONMENT", "unknown"),
        "database_type": os.getenv("DB_TYPE", "postgresql"),
        "host": os.getenv("HOST", "0.0.0.0"),
        "port": os.getenv("PORT", "8000"),
        "has_dashscope_key": bool(os.getenv("DASHSCOPE_API_KEY")),
        "server_time": datetime.utcnow()
    }

# 测试菜谱端点
@app.get("/api/recipes/test")
async def test_recipes():
    return {
        "message": "菜谱API测试成功",
        "sample_recipes": [
            {
                "id": "1",
                "name": "宫保鸡丁",
                "difficulty": "中等",
                "cooking_time": 30,
                "cuisine": "川菜"
            },
            {
                "id": "2", 
                "name": "糖醋里脊",
                "difficulty": "简单",
                "cooking_time": 25,
                "cuisine": "鲁菜"
            }
        ]
    }

if __name__ == "__main__":
    import uvicorn
    
    host = os.getenv("HOST", "0.0.0.0")
    port = int(os.getenv("PORT", "8000"))
    
    uvicorn.run(
        "app:app",
        host=host,
        port=port,
        reload=False,
        log_level="info"
    )
EOF
    
    print_message "应用文件创建完成"
}

# 安装Python依赖
install_dependencies() {
    print_message "安装Python依赖..."
    
    cd /opt/recipe_app
    source venv/bin/activate
    
    pip install -r requirements.txt
    
    print_message "Python依赖安装完成"
}

# 创建系统服务
create_systemd_service() {
    print_message "创建系统服务..."
    
    cat > /etc/systemd/system/recipe-app.service << EOF
[Unit]
Description=Recipe Database API Service
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
User=root
WorkingDirectory=/opt/recipe_app
Environment=PATH=/opt/recipe_app/venv/bin
ExecStart=/opt/recipe_app/venv/bin/python app.py
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
    
    # 重新加载systemd配置
    systemctl daemon-reload
    
    # 启用并启动服务
    systemctl enable recipe-app
    systemctl start recipe-app
    
    print_message "系统服务创建完成"
}

# 安装和配置Nginx
install_nginx() {
    print_message "安装配置Nginx..."
    
    # 安装Nginx
    apt install -y nginx
    
    # 创建Nginx配置
    cat > /etc/nginx/sites-available/recipe-app << EOF
server {
    listen 80;
    server_name $SERVER_NAME;

    # API代理
    location / {
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    # 静态文件
    location /static/ {
        alias /opt/recipe_app/static/;
        expires 1y;
        add_header Cache-Control "public, immutable";
    }
    
    # API文档
    location /docs {
        proxy_pass http://127.0.0.1:8000/docs;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
}
EOF
    
    # 启用站点
    ln -sf /etc/nginx/sites-available/recipe-app /etc/nginx/sites-enabled/
    rm -f /etc/nginx/sites-enabled/default
    
    # 测试Nginx配置
    nginx -t
    
    # 启动Nginx
    systemctl enable nginx
    systemctl restart nginx
    
    print_message "Nginx安装配置完成"
}

# 测试部署
test_deployment() {
    print_message "测试部署..."
    
    # 等待服务启动
    sleep 5
    
    # 测试应用服务
    if systemctl is-active --quiet recipe-app; then
        print_message "✅ 应用服务运行正常"
    else
        print_error "❌ 应用服务启动失败"
        systemctl status recipe-app
        return 1
    fi
    
    # 测试HTTP接口
    if curl -s http://localhost:8000/ > /dev/null; then
        print_message "✅ HTTP接口响应正常"
    else
        print_error "❌ HTTP接口无响应"
        return 1
    fi
    
    # 测试数据库连接
    if curl -s http://localhost:8000/health | grep -q "healthy"; then
        print_message "✅ 数据库连接正常"
    else
        print_warning "⚠️ 数据库连接可能有问题"
    fi
    
    print_message "部署测试完成"
}

# 显示部署结果
show_results() {
    print_message "部署完成！"
    echo
    echo -e "${GREEN}🎉 恭喜！您的云端菜谱数据库已成功部署${NC}"
    echo
    echo -e "${BLUE}📱 访问信息:${NC}"
    echo "  🌐 主页面: http://$SERVER_NAME/"
    echo "  📚 API文档: http://$SERVER_NAME/docs"
    echo "  ❤️ 健康检查: http://$SERVER_NAME/health"
    echo "  ℹ️ 系统信息: http://$SERVER_NAME/info"
    echo
    echo -e "${BLUE}🔧 管理命令:${NC}"
    echo "  查看服务状态: systemctl status recipe-app"
    echo "  重启服务: systemctl restart recipe-app"
    echo "  查看日志: journalctl -u recipe-app -f"
    echo "  进入应用目录: cd /opt/recipe_app"
    echo
    echo -e "${BLUE}📊 数据库信息:${NC}"
    echo "  数据库类型: PostgreSQL"
    echo "  数据库名: recipe_db"
    echo "  用户名: postgres"
    echo "  密码: [已设置]"
    echo
    echo -e "${YELLOW}📝 下一步:${NC}"
    echo "  1. 在浏览器中访问上述链接测试服务"
    echo "  2. 使用API文档了解接口使用方法"
    echo "  3. 开始集成到您的应用中"
    echo
    echo -e "${GREEN}✨ 部署脚本执行完成！${NC}"
}

# 错误处理函数
handle_error() {
    print_error "部署过程中发生错误，请检查上述输出"
    print_info "如需帮助，请查看日志: journalctl -u recipe-app -f"
    exit 1
}

# 主函数
main() {
    # 捕获错误
    trap handle_error ERR
    
    show_banner
    check_root
    check_os
    collect_config
    
    print_message "开始自动部署，请稍候..."
    echo
    
    update_system
    install_basic_tools
    install_python
    install_postgresql
    setup_firewall
    setup_app_environment
    create_app_files
    install_dependencies
    create_systemd_service
    install_nginx
    test_deployment
    
    show_results
}

# 运行主函数
main "$@"
